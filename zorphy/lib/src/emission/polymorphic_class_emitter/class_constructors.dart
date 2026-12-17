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

  /// The NAMED constructors a value spec declared, mirrored onto the concrete
  /// class (issue #1169).
  ///
  /// [c] is the class builder as far as it has been assembled, so this sees
  /// every member the finished class carries and never declares a constructor
  /// whose name one of them already uses (Dart shares one namespace between
  /// named constructors and members).
  ///
  /// Two shapes are mirrored, each only when the generated class can reproduce
  /// it EXACTLY:
  ///
  ///  * a GENERATIVE constructor: its parameter list and its whole
  ///    initializer list (asserts and transforms included) travel verbatim.
  ///    It is emitted only when every final field is initialized by a field
  ///    formal or by an `x = ...` initializer entry, since an omitted field
  ///    would be an uninitialized final;
  ///  * a REDIRECTING constructor: emitted only when its target is a
  ///    constructor the class actually has (the generated seam, the mirrored
  ///    unnamed one, or another mirrored named one). The target set grows to a
  ///    fixpoint, because a redirect may name a later declaration.
  List<Constructor> _namedConstructors(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
    ClassBuilder c,
  ) {
    if (node.archetype != ArchetypeKind.value || node.isUnion) return const [];
    if (node.namedConstructors.isEmpty) return const [];
    final taken = <String>{
      for (final field in c.fields.build()) field.name,
      for (final method in c.methods.build()) method.name ?? '',
      for (final constructor in c.constructors.build()) constructor.name ?? '',
    };
    final fieldNames = {for (final field in fields) field.name};
    // A declaration whose name the class already uses can never be emitted.
    final allowed = <ZorphyNamedConstructorIr>[];
    for (final constructor in node.namedConstructors) {
      if (!taken.add(constructor.name)) {
        _logNamedSkipped(
          node,
          constructor.name,
          'the class already declares a member with that name',
        );
        continue;
      }
      allowed.add(constructor);
    }
    // Constructors the class will certainly have, by name, with the parameter
    // shape each one exposes: the boundary seam and the mirrored unnamed one
    // come from the finished class builder; a mirrored named one is recorded
    // as it is admitted. A redirect is legal only against a target whose
    // GENERATED signature accepts the alias's arguments and whose constness
    // the alias can live with (a const factory may not redirect to a
    // non-const constructor).
    final fieldTypes = <String, String>{
      for (final field in fields) field.name: _lowerType(field.emittedType),
    };
    final available = <String, _ConstructorSignature>{
      for (final constructor in c.constructors.build())
        constructor.name ?? '': _ConstructorSignature.of(
          constructor,
          fieldTypes,
        ),
    };
    final emitted = <String>{};
    for (final constructor in allowed) {
      if (constructor.redirectTarget != null) continue;
      if (!_initializesEveryField(constructor, fieldNames)) {
        _logNamedSkipped(
          node,
          constructor.name,
          'its parameter and initializer list do not initialize every field',
        );
        continue;
      }
      available[constructor.name] = _ConstructorSignature.of(
        _namedConstructor(node, constructor, fieldTypes),
        fieldTypes,
      );
      emitted.add(constructor.name);
    }
    // A redirect may target a constructor declared after it, so iterate.
    var progress = true;
    while (progress) {
      progress = false;
      for (final constructor in allowed) {
        final target = constructor.redirectTarget;
        if (target == null) continue;
        if (available.containsKey(constructor.name)) continue;
        final name = _redirectTargetName(target, node);
        final targetSignature = name == null ? null : available[name];
        if (targetSignature == null) continue;
        final mirrored = _namedConstructor(node, constructor, fieldTypes);
        final signature = _ConstructorSignature.of(mirrored, fieldTypes);
        if (!signature.canRedirectTo(targetSignature)) continue;
        available[constructor.name] = signature;
        emitted.add(constructor.name);
        progress = true;
      }
    }
    for (final constructor in allowed) {
      final target = constructor.redirectTarget;
      if (target == null || emitted.contains(constructor.name)) continue;
      final name = _redirectTargetName(target, node);
      _logNamedSkipped(
        node,
        constructor.name,
        name != null && available.containsKey(name)
            ? 'its parameter list is not compatible with its redirect target'
            : 'its redirect target is not a constructor the class declares',
      );
    }
    return [
      for (final constructor in node.namedConstructors)
        if (emitted.contains(constructor.name))
          _namedConstructor(node, constructor, fieldTypes),
    ];
  }

  /// Whether [constructor] initializes every field named in [fieldNames].
  bool _initializesEveryField(
    ZorphyNamedConstructorIr constructor,
    Set<String> fieldNames,
  ) {
    final initialized = <String>{};
    for (final parameter in constructor.parameters) {
      if (parameter.isFieldFormal) initialized.add(parameter.name);
    }
    for (final initializer in constructor.initializers) {
      final match = RegExp(r'^\s*([A-Za-z_$][\w$]*)\s*=')
          .firstMatch(initializer);
      if (match != null) initialized.add(match.group(1)!);
    }
    return fieldNames.every(initialized.contains);
  }

  /// The constructor [target] names on [node]'s generated class, or `null`
  /// when it names anything else. `''` is the unnamed constructor.
  String? _redirectTargetName(String target, ZorphyNodeIr node) {
    var text = target.trim();
    // Generic type arguments have no place in a constructor target.
    text = text.replaceAll(RegExp(r'<[^<>]*>'), '');
    text = _lowerType(text);
    final self = node.cleanName;
    if (text == self) return '';
    if (text.startsWith('$self.')) return text.substring(self.length + 1);
    return null;
  }

  /// One mirrored named constructor: the parameter list and the initializer
  /// list (or redirect) as the spec declared them. [fieldTypes] resolves an
  /// untyped field formal to the type its storage already has.
  Constructor _namedConstructor(
    ZorphyNodeIr node,
    ZorphyNamedConstructorIr source,
    Map<String, String> fieldTypes,
  ) {
    return Constructor((ctor) {
      ctor.name = source.name;
      ctor.constant = source.isConst;
      if (source.isFactory) ctor.factory = true;
      ctor.docs.addAll(source.documentation);
      // A collection field formal stores the caller's collection as-is (a
      // field formal cannot snapshot): say so where the mirror hands out a
      // mutable-collection entry point, and name the seam that copies.
      if (source.parameters.any(
        (parameter) =>
            parameter.isFieldFormal &&
            _collectionType(fieldTypes[parameter.name] ?? '') != null,
      )) {
        ctor.docs.addAll(const [
          '///',
          '/// The collection parameters are FIELD FORMALS: this constructor',
          "/// does not copy them, so a mutable collection handed here becomes",
          "/// this value's contents. Pass an immutable collection, or use",
          '/// [fromTrusted], which snapshots every collection it is handed.',
        ]);
      }
      for (final parameter in source.parameters) {
        final emitted = Parameter((spec) {
          spec.name = parameter.name;
          if (parameter.isFieldFormal) {
            spec.toThis = true;
            // A field formal MAY carry its own type, narrower than the
            // field's (`int this.n` on a `num n`): dropping it would widen
            // the generated parameter and accept what the spec rejects. The
            // implicit type (the field's own) is left off so the mirror stays
            // byte-identical to the source.
            final type = parameter.type;
            if (type != null) {
              final lowered = _lowerType(type);
              if (fieldTypes[parameter.name] != lowered) {
                spec.type = referType(lowered);
              }
            }
          } else if (parameter.type != null) {
            spec.type = referType(_lowerType(parameter.type!));
          }
          if (parameter.isNamed) {
            spec.named = true;
            spec.required = parameter.isRequired;
          }
          final defaultValue = parameter.defaultValue;
          if (defaultValue != null) {
            spec.defaultTo = Code(_rewriteVariants(defaultValue));
          }
        });
        if (parameter.isNamed || parameter.isOptionalPositional) {
          ctor.optionalParameters.add(emitted);
        } else {
          ctor.requiredParameters.add(emitted);
        }
      }
      for (final initializer in source.initializers) {
        ctor.initializers.add(Code(_rewriteVariants(initializer)));
      }
      final target = source.redirectTarget;
      if (target != null) {
        final name = _redirectTargetName(target, node) ?? '';
        ctor.redirect = refer(
          name.isEmpty ? node.cleanName : '${node.cleanName}.$name',
        );
      }
    });
  }

  void _logNamedSkipped(ZorphyNodeIr node, String name, String why) {
    // ignore: avoid_print
    print(
      'zorphy: value ${node.cleanName} — skipped named constructor '
      '"$name": $why',
    );
  }
}

/// The parameter shape of one constructor the generated class declares, used
/// to decide whether a mirrored redirect can legally target it.
///
/// The alias forwards its positional arguments in order and its named ones by
/// name, so legality is a question about THIS shape: the target must accept
/// every forwarded argument, must not require one the alias does not supply,
/// and a `const` alias may only redirect to a `const` target.
final class _ConstructorSignature {
  _ConstructorSignature._({
    required this.isConst,
    required this.requiredPositional,
    required this.optionalPositional,
    required this.named,
  });

  /// Reads a code_builder [constructor] as the analyzer will see it;
  /// [fieldTypes] resolves an untyped field formal to its field's type.
  factory _ConstructorSignature.of(
    Constructor constructor,
    Map<String, String> fieldTypes,
  ) {
    final requiredPositional = <_ParamShape>[];
    final optionalPositional = <_ParamShape>[];
    final named = <String, _ParamShape>{};
    for (final parameter in constructor.requiredParameters) {
      requiredPositional.add(_ParamShape.of(parameter, fieldTypes));
    }
    for (final parameter in constructor.optionalParameters) {
      final shape = _ParamShape.of(parameter, fieldTypes);
      if (parameter.named) {
        named[shape.name] = shape;
      } else {
        optionalPositional.add(shape);
      }
    }
    return _ConstructorSignature._(
      isConst: constructor.constant,
      requiredPositional: requiredPositional,
      optionalPositional: optionalPositional,
      named: named,
    );
  }

  final bool isConst;
  final List<_ParamShape> requiredPositional;
  final List<_ParamShape> optionalPositional;
  final Map<String, _ParamShape> named;

  int get positionalCount =>
      requiredPositional.length + optionalPositional.length;

  _ParamShape positionalAt(int index) => index < requiredPositional.length
      ? requiredPositional[index]
      : optionalPositional[index - requiredPositional.length];

  /// Whether a constructor with this parameter list may redirect to
  /// [target].
  bool canRedirectTo(_ConstructorSignature target) {
    // A const redirecting factory may only target a const constructor.
    if (isConst && !target.isConst) return false;
    // Positional arguments are forwarded in order: the target must accept
    // every one, and must not require more than are supplied.
    if (positionalCount < target.requiredPositional.length) return false;
    if (positionalCount > target.positionalCount) return false;
    for (var index = 0; index < positionalCount; index++) {
      if (!_assignableType(
        positionalAt(index).type,
        target.positionalAt(index).type,
      )) {
        return false;
      }
    }
    // A named argument is forwarded by name: the target must declare it...
    for (final entry in named.entries) {
      final targetParam = target.named[entry.key];
      if (targetParam == null) return false;
      if (!_assignableType(entry.value.type, targetParam.type)) return false;
    }
    // ...and every required named parameter of the target must be supplied.
    for (final entry in target.named.entries) {
      if (entry.value.required && !named.containsKey(entry.key)) return false;
    }
    return true;
  }
}

/// One parameter of a [_ConstructorSignature].
final class _ParamShape {
  _ParamShape.of(Parameter parameter, Map<String, String> fieldTypes)
    : name = parameter.name,
      required = parameter.required,
      type =
          parameter.type?.symbol ??
          (parameter.toThis ? fieldTypes[parameter.name] : null);

  final String name;
  final bool required;

  /// The parameter's type as source text; `null` is `dynamic` (an untyped
  /// plain parameter).
  final String? type;
}

/// Whether a value of type [from] can be passed where [to] is expected.
///
/// Both are source text, and only an exact match (or an absent type on
/// either side, which is `dynamic`) is provably assignable without a subtype
/// oracle. A mismatch is treated as incompatible: the mirror skips rather
/// than emitting a redirect the analyzer would reject.
bool _assignableType(String? from, String? to) {
  if (from == null || to == null) return true;
  return from == to;
}
