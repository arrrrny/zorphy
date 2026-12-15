/// Constructor emission: const, fromTrusted and spec-const forms.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension _PolymorphicClassConstructors on PolymorphicClassEmitter {
  /// `const Notification();` — the no-argument const constructor.
  ///
  /// A sealed root always gets one (a subtype chains to it through
  /// `extends`); a leaf gets one only when it declares no fields, since an
  /// uninitialized `final` field is a compile error.
  Constructor _constConstructor() {
    return Constructor((ctor) {
      ctor.constant = true;
    });
  }

  /// `OrderNotification.fromTrusted({required this.id, this.priority = 3, ...});`
  ///
  /// A defaulted field is OPTIONAL here and carries the spec's declared
  /// default; only a field with neither a default nor nullability stays
  /// `required` (issue #1018).
  ///
  /// A collection field (`List`/`Set`/`Map`) is DEFENSIVELY COPIED at
  /// construction, so a caller that keeps and later mutates the list/map it
  /// passed cannot change an already-built value (#284). The copy is what
  /// drops `const`: a constructor with an initializer list cannot be const, so
  /// a class with at least one collection field emits a non-const
  /// `fromTrusted`, while a scalar-only class keeps the const form.
  ///
  /// The parameters live in [Constructor.optionalParameters] with `named` +
  /// `required` set, because code_builder renders `{…}` only for optional
  /// parameters — `requiredParameters` always renders positionally.
  Constructor _fromTrustedConstructor(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
  ) {
    final hasCollection = fields.any(
      (field) => _collectionType(field.emittedType) != null,
    );
    return Constructor((ctor) {
      ctor.name = 'fromTrusted';
      ctor.constant = !hasCollection;
      for (final field in fields) {
        final defaultValue = PolymorphicClassEmitter.portableConstructorDefault(
          field.constructorDefault,
          selfLowered: node.cleanName,
          staticMemberNames: field.staticMemberNames,
        );
        final snapshot = _collectionSnapshot(field.emittedType);
        if (snapshot == null) {
          // A field-formal parameter must NOT carry its own type:
          // `required String this.id` is not Dart, `required this.id` is.
          // A NULLABLE field is optional: `required this.note` on a
          // `String?` field would reject the null it exists to allow.
          // A DEFAULTED field is optional too, carrying the spec's own
          // default: the seam still takes it explicitly when a caller has
          // one, but a config archetype instantiates with no boilerplate.
          ctor.optionalParameters.add(
            Parameter((p) {
              p.name = field.name;
              p.named = true;
              p.required = defaultValue == null && !field.isNullable;
              p.toThis = true;
              if (defaultValue != null) p.defaultTo = Code(defaultValue);
            }),
          );
          continue;
        }
        // A collection is taken as a plain parameter and snapshotted in the
        // initializer list: `items = List<String>.unmodifiable(items)` for
        // every archetype (#1040 for a value object, aligned across
        // entity/state/value by #1137); null-guarded for a nullable field,
        // where an explicit null stays null.
        ctor.optionalParameters.add(
          Parameter((p) {
            p.name = field.name;
            p.named = true;
            p.required = defaultValue == null && !field.isNullable;
            // Lower `$` here exactly as the storage field, `copyWith` and the
            // variant factories do: a `$`-prefixed element type would emit a
            // parameter the generated library cannot resolve (#285 review).
            p.type = referType(_lowerType(field.emittedType));
            if (defaultValue != null) p.defaultTo = Code(defaultValue);
          }),
        );
        final name = field.name;
        ctor.initializers.add(
          Code(
            field.isNullable
                ? '$name = $name == null ? null : $snapshot($name)'
                : '$name = $snapshot($name)',
          ),
        );
      }
    });
  }

  /// `const ZfaRoute({required this.path, this.middleware = const <Type>[]});`
  /// — the spec's OWN `const` unnamed constructor, mirrored (issue #823).
  ///
  /// `fromTrusted` is the boundary seam: it takes every field, requires every
  /// non-nullable field that carries no default, and snapshots each
  /// collection, which is what makes it non-`const` for a class holding one. An archetype that must live in a
  /// CONST context — a Dart annotation, a `const` default, a const-evaluated
  /// field — needs the constructor the spec declared instead, so this mirrors
  /// that parameter list verbatim: same names, same order, same requiredness,
  /// same defaults.
  ///
  /// The parameters are FIELD FORMALS (`this.middleware`), so nothing is
  /// snapshotted and `const` survives: a const list literal is immutable
  /// already, which is why a CONST call site cannot hand this constructor a
  /// mutable list by accident. A plain, non-`const` call is a different
  /// matter — it aliases the caller's collection rather than copying it — so
  /// the emitted constructor carries a doc comment naming `fromTrusted` as
  /// the snapshotting entry point.
  ///
  /// Emitted only when the list can initialize the whole class — every
  /// parameter names a field and every field has a parameter. A partial list
  /// would leave an uninitialized `final` (a compile error) and a parameter
  /// that names no field has no storage to initialize, so either shape keeps
  /// today's output: the class falls back to `fromTrusted` alone. A fieldless
  /// class is skipped for the same reason in reverse — `const X();` already
  /// exists, and mirroring `const $X()` would declare it twice.
  ///
  /// The carry is SIGNATURE ONLY. `HierarchyResolver` already refuses a
  /// declaration whose initializers (asserts included) state an invariant or
  /// a transform this constructor cannot reproduce, a redirecting factory
  /// whose target's checks would not travel, a default naming one of the spec
  /// class's own static members (the generated class does not re-declare
  /// them), and a default naming a member of another archetype (whether THAT
  /// class got a mirror is decided per class, not knowable here). A default's
  /// `$Child` type references lower to the generated `Child` like every other
  /// spliced fragment: the generated class does not implement `$Child`, so
  /// `const <$Child>[]` left verbatim would not type-check against the field
  /// it initializes.
  Constructor? _specConstConstructor(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
  ) {
    final params = node.constConstructorParams;
    if (params == null || fields.isEmpty) return null;
    final fieldNames = {for (final field in fields) field.name};
    if (params.length != fieldNames.length) return null;
    for (final param in params) {
      if (!fieldNames.contains(param.name)) return null;
    }
    return Constructor((ctor) {
      ctor.constant = true;
      ctor.docs.addAll(const [
        '/// Mirrors the spec constructor, so a caller can build this value',
        '/// where a constant is required — an annotation, a `const` default.',
        '///',
        '/// The parameters are FIELD FORMALS: no collection field is copied, so',
        "/// a mutable collection handed here becomes this value's contents.",
        '/// Pass an immutable collection, or use [fromTrusted], which snapshots',
        '/// every collection it is handed.',
      ]);
      for (final param in params) {
        final parameter = Parameter((spec) {
          spec.name = param.name;
          // A field formal MUST NOT carry its own type: `required String
          // this.path` is not Dart, `required this.path` is.
          spec.toThis = true;
          spec.named = param.isNamed;
          // `required` is a NAMED-parameter keyword; a required POSITIONAL
          // parameter is expressed by living in `requiredParameters`.
          spec.required = param.isNamed && param.isRequired;
          final defaultValue = param.defaultValue;
          if (defaultValue != null) {
            // The token-aware `$`-lowering every spliced fragment gets: the
            // generated class is `Child`, never `$Child` (see the doc above).
            spec.defaultTo = Code(_rewriteVariants(defaultValue));
          }
        });
        if (param.isNamed || !param.isRequired) {
          ctor.optionalParameters.add(parameter);
        } else {
          ctor.requiredParameters.add(parameter);
        }
      }
    });
  }
}
