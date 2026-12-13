import 'package:code_builder/code_builder.dart';
import 'package:zorphy_annotation/zorphy.dart' show ZorphyPatchWire;

import '../ast/type_ref.dart';
import '../common/name_type.dart';
import '../emission/emitter.dart';
import '../helpers.dart' as helpers;
import 'emission_name_helpers.dart';

/// Emits the polymorphic patch surface for a sealed hierarchy (ISSUE-009).
///
/// A polymorphic root (`abstract class $$Notification`) gets no patch from
/// legacy emitter: the root is abstract, so `PatchClassGenerator` returns
/// early. A caller holding a heterogeneous `List<Notification>` therefore
/// cannot apply a shared-field update (`markAllRead`) without downcasting every
/// element first.
///
/// This emitter closes the gap with:
///
/// * [emitRoot] — the surface the issue names:
///   - `sealed class <Root>Patch implements ZorphyPatch<<Root>>`, declaring the
///     root's shared fields as [PatchValue] getters, and
///   - `<Root>SharedPatch`, the concrete patch the const `.shared(...)` factory
///     redirects to. Its `apply` dispatches on the target's runtime type and
///     delegates to that subtype's own patch, so one shared update reaches
///     every concrete subtype while preserving each element's type.
/// * [emitSubtypePatch] — the concrete `<Subtype>Patch`, which extends the root
///   patch and narrows `apply` to its own entity.
///
/// ## Why subtypes extend rather than implement two patch interfaces
///
/// The issue's sketch has `<Subtype>Patch implements <Root>Patch, ZorphyPatch<<Subtype>>`. That is not expressible in Dart: a class gets one
/// signature per member name, and those two interfaces demand different ones
/// (`compose(ZorphyPatch<Root>)` vs `compose(ZorphyPatch<Subtype>)`), while
/// `ZorphyPatch` uses its type parameter in both parameter and return
/// position, so the two instantiations are unrelated types.
///
/// Extending the root patch keeps the property the issue is after — a mixed
/// collection holds every subtype's patch behind `<Root>Patch`, and one shared
/// update applies to all of it — and the subtype still narrows `apply`:
///
/// * the return type narrows covariantly (`OrderNotification` is a
///   `Notification`), and
/// * the parameter narrows via `covariant` (legal for overrides), so applying
///   an `OrderNotificationPatch` to a `PriceDropNotification` fails with a
///   `TypeError` at the call rather than silently skipping the element — the
///   loud failure a bulk update needs, since a silently skipped element in a
///   mixed collection is data loss nobody sees.
///
/// ## The `copyWith` contract a patch relies on
///
/// Every emitted `apply` rebuilds its target through the entity's own
/// `copyWith`, passing `field.isUnchanged ? target.field : field.valueOrNull`.
/// That is the correct call for a patch — `valueOrNull` is `null` only for a
/// deliberate [PatchValue.set(null)] — but the guarantee "a nullable field can
/// be cleared" holds only when that `copyWith` can tell an explicit `null`
/// apart from an omitted argument. A `copyWith` written as
/// `readAt: readAt ?? this.readAt` cannot: it treats a deliberate clear as
/// "keep the current value" and the update is silently dropped.
///
/// The entity-side contract is therefore:
///
/// * an **omitted** argument keeps the current value, and
/// * an argument passed as `null` **clears** the field.
///
/// A `copyWith` that satisfies it uses a sentinel default for its nullable
/// parameters (`Object? readAt = _unset`) instead of `T? readAt` with `??`.
/// See the runtime fixture `test/runtime/fixtures/notification.dart` for the
/// shape, and `polymorphic_patch_test.dart` for the clearing cases.
///
/// Everything is assembled as [Spec] objects and formatted by [ZorphyEmitter]:
/// no source text is concatenated here, matching legacy emitter.
class PolymorphicPatchEmitter {
  /// Creates an emitter.
  ///
  /// [nodeTypes] names every Zorphy node the generated library declares a
  /// codec for (`<Name>.fromWire` / `<Name>.toWire`). A field of one of those
  /// types travels as its own wire map, exactly like the entity boundary
  /// codec, so the patch decodes it through `fromWire` and encodes it through
  /// `toWire` instead of treating it as an atomic live instance (zorphy#1035).
  /// The default is empty: a caller with no hierarchy (the golden suites)
  /// keeps the scalar `is`-test behavior.
  const PolymorphicPatchEmitter({this.nodeTypes = const {}});

  /// The Zorphy node type names that carry a boundary codec in this library.
  final Set<String> nodeTypes;

  /// The name of the `apply` member — narrowed on subtypes.
  static const String applyMethodName = 'apply';

  /// The const factory that builds a root-typed update.
  static const String sharedConstructorName = 'shared';

  /// Suffix of the concrete class [sharedConstructorName] redirects to.
  static const String sharedPatchSuffix = 'SharedPatch';

  /// Emits the root's polymorphic patch surface: the sealed `<Root>Patch` and
  /// the `<Root>SharedPatch` its `.shared(...)` factory builds.
  ///
  /// [fields] are the root's shared fields, in declaration order.
  /// [subtypeNames] are the concrete subtype class names (without `$`); each
  /// must also get an [emitSubtypePatch] result so the shared patch's dispatch
  /// arms resolve.
  ///
  /// Throws [ArgumentError] when [subtypeNames] is empty: a sealed root with no
  /// concrete subtypes has nothing to dispatch to, so a shared patch for it
  /// could never apply, and emitting one would be a silent trap.
  String emitRoot({
    required String rootName,
    required List<NameTypeClassComment> fields,
    required List<String> subtypeNames,
    Map<String, Map<String, String>> subtypeFieldTypes = const {},
    Map<String, String> pointerConstNames = const {},
  }) {
    _requireSubtypes(subtypeNames);
    _requireNoReservedFields(fields);
    return _emit([
      buildRootClass(
        rootName: rootName,
        fields: fields,
        subtypeNames: subtypeNames,
      ),
      buildSharedClass(
        rootName: rootName,
        fields: fields,
        subtypeNames: subtypeNames,
        subtypeFieldTypes: subtypeFieldTypes,
        pointerConstNames: pointerConstNames,
      ),
    ]);
  }

  /// Emits the concrete `<Subtype>Patch` for a subtype of a polymorphic root.
  ///
  /// The result extends `<Root>Patch`, so a mixed collection can hold every
  /// subtype's patch behind one type, and narrows [applyMethodName] to
  /// [subtypeName].
  String emitSubtypePatch({
    required String subtypeName,
    required String rootName,
    required List<NameTypeClassComment> fields,
    required List<String> sharedFields,
    String? basePatchName,
    Map<String, String> pointerConstNames = const {},
  }) {
    _requireNoReservedFields(fields);
    return _emit([
      buildSubtypeClass(
        subtypeName: subtypeName,
        rootName: rootName,
        fields: fields,
        sharedFields: sharedFields,
        basePatchName: basePatchName,
        pointerConstNames: pointerConstNames,
      ),
    ]);
  }

  /// Emits the concrete `<Name>Patch` for a STANDALONE entity — one with no
  /// hierarchy to dispatch across (ISSUE-0223, arrrrny/zorphy#223).
  ///
  /// A standalone entity has no root patch to extend, so the result is a
  /// single concrete class implementing `ZorphyPatch<<Name>>` directly: the
  /// same field/algebra surface [buildSubtypeClass] emits for a leaf, minus
  /// the `extends` edge, plus the `with<Name>` fluent builders
  /// [MockFixtureEmitter]'s `samplePatch()` builds through.
  String emitStandalone({
    required String name,
    required List<NameTypeClassComment> fields,
    Map<String, String> pointerConstNames = const {},
  }) {
    _requireNoReservedFields(fields);
    return _emit([
      buildSubtypeClass(
        subtypeName: name,
        rootName: name,
        fields: fields,
        sharedFields: const [],
        standalone: true,
        pointerConstNames: pointerConstNames,
      ),
    ]);
  }

  /// Emits the concrete `<Name>Patch` for an ABSTRACT INTERMEDIATE node
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// The intermediate is a real patch surface, not a `typedef` alias to the
  /// root: it extends [basePatchName] (the root patch, or the nearest
  /// intermediate patch), declares the intermediate's OWN fields as concrete
  /// [PatchValue] members, and carries the full diff/apply/compose/invert/wire
  /// algebra. A leaf below it extends THIS patch, so the intermediate's fields
  /// are patchable through the intermediate surface.
  ///
  /// The intermediate class is concrete (it is instantiated directly by
  /// `diff`, the fluent builders, `compose`, `invert` and `fromWire`) and has
  /// no `copyWith`, so its [applyMethodName] dispatches to the concrete leaves
  /// under it — the same shape the root's shared patch uses — rebuilding each
  /// through its own `copyWith` while leaving the leaf-only fields untouched.
  String emitIntermediatePatch({
    required String name,
    required String rootName,
    required String basePatchName,
    required List<NameTypeClassComment> fields,
    required List<String> sharedFields,
    required List<String> leafNames,
    Map<String, Map<String, String>> leafFieldTypes = const {},
    Map<String, String> pointerConstNames = const {},
  }) {
    _requireNoReservedFields(fields);
    return _emit([
      buildIntermediateClass(
        name: name,
        rootName: rootName,
        basePatchName: basePatchName,
        fields: fields,
        sharedFields: sharedFields,
        leafNames: leafNames,
        leafFieldTypes: leafFieldTypes,
        pointerConstNames: pointerConstNames,
      ),
    ]);
  }

  /// Builds the intermediate patch [Class] spec [emitIntermediatePatch] wraps.
  Class buildIntermediateClass({
    required String name,
    required String rootName,
    required String basePatchName,
    required List<NameTypeClassComment> fields,
    required List<String> sharedFields,
    required List<String> leafNames,
    Map<String, Map<String, String>> leafFieldTypes = const {},
    Map<String, String> pointerConstNames = const {},
  }) {
    final intermediate = _clean(name);
    final root = _clean(rootName);
    final patchName = '${intermediate}Patch';
    final shared = sharedFields.toSet();

    return Class((c) {
      c
        ..name = patchName
        ..extend = referType(basePatchName);

      c.constructors.add(
        Constructor((con) {
          for (final field in fields) {
            con.optionalParameters.add(_fieldParameter(field));
            con.initializers.add(_fieldInitializer(field));
          }
        }),
      );

      for (final field in fields) {
        final isShared =
            shared.contains(field.name) ||
            shared.contains(_memberName(field.name));
        c.fields.add(_patchValueField(field, overridesRoot: isShared));
      }

      for (final field in fields) {
        c.methods.add(
          _fluentBuilder(patchName: patchName, field: field, fields: fields),
        );
      }

      c.methods.add(_isEmptyGetter(fields));
      c.methods.add(_isNotEmptyGetter());
      c.methods.add(
        _changedPathsGetter(
          fields,
          entityName: intermediate,
          overridesRoot: true,
          pointerConstNames: pointerConstNames,
        ),
      );
      c.methods.add(
        _intermediateApplyMethod(
          intermediate,
          fields,
          leafNames,
          leafFieldTypes,
        ),
      );
      c.methods.add(_concreteComposeMethod(root, fields, patchName));
      c.methods.add(
        _concreteInvertMethod(
          root,
          fields,
          patchName,
          entityName: intermediate,
          guardKind: true,
        ),
      );
      c.methods.add(_concreteToWireMethod(fields));
      c.methods.add(
        _concreteToEnvelopeMethod(
          entityType: intermediate,
          fields: fields,
          patchKind: intermediate,
        ),
      );
      c.methods.add(_concreteFromWire(patchName, fields));
      c.methods.add(_diffMethod(intermediate, fields));
    });
  }

  /// The intermediate patch's `apply`: dispatch each concrete leaf under the
  /// intermediate to its own `copyWith`, writing only the fields this patch
  /// carries (the intermediate's payload) and leaving leaf-only fields intact.
  Method _intermediateApplyMethod(
    String intermediate,
    List<NameTypeClassComment> fields,
    List<String> leafNames,
    Map<String, Map<String, String>> leafFieldTypes,
  ) => Method((m) {
    m
      ..name = applyMethodName
      ..returns = referType(intermediate)
      ..requiredParameters.add(_covariantTarget(intermediate));
    m.annotations.add(refer('override'));

    if (leafNames.isEmpty) {
      // No concrete leaf to dispatch to: the only honest answer is the loud
      // failure the shared patch uses for an unmatched target.
      m.body = Code(
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
    } else {
      final lines = <String>['if (isEmpty) return target;'];
      for (final leafName in leafNames) {
        final leaf = _clean(leafName);
        lines.add('if (target is $leaf) {');
        lines.add('return target.copyWith(');
        for (final f in fields) {
          final narrowed = leafFieldTypes[leaf]?[f.name];
          lines.add(
            '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
          );
        }
        lines.add(');');
        lines.add('}');
      }
      lines.add(
        'throw ArgumentError.value(target, \'target\', '
        '\'${intermediate}Patch cannot apply to \${target.runtimeType}\');',
      );
      m.body = Code(lines.join('\n'));
    }
  });

  /// Formats each spec individually and joins them.
  ///
  /// [ZorphyEmitter.emitSpecs] formats only when it receives a single spec and
  /// otherwise hands the specs through unformatted, so a multi-class emission
  /// (root + shared) goes out one formatted class at a time.
  static String _emit(List<Spec> specs) => specs
      .map((spec) => ZorphyEmitter.shared.emitSpecs([spec]).trim())
      .where((source) => source.isNotEmpty)
      .join('\n\n');

  /// Builds the sealed root patch [Class] spec.
  ///
  /// Exposed separately from [emitRoot] so a caller can fold the spec into a
  /// larger library instead of re-parsing emitted text.
  Class buildRootClass({
    required String rootName,
    required List<NameTypeClassComment> fields,
    required List<String> subtypeNames,
  }) {
    _requireSubtypes(subtypeNames);
    final root = _clean(rootName);
    final patchName = '${root}Patch';

    return Class((c) {
      c
        ..name = patchName
        ..sealed = true
        ..implements.add(referType('ZorphyPatch<$root>'));

      // A const constructor is what every concrete patch extends.
      c.constructors.add(
        Constructor((con) {
          con.constant = true;
        }),
      );

      // The `.shared(...)` factory the issue names: one call builds a
      // root-typed update for a whole heterogeneous collection. It is a
      // FACTORY, not a redirecting const constructor — Dart forbids a
      // redirecting constructor from carrying optional parameters, and the
      // shared fields are exactly that.
      c.constructors.add(
        Constructor((con) {
          con
            ..name = sharedConstructorName
            ..factory = true;
          for (final field in fields) {
            con.optionalParameters.add(_fieldParameter(field));
          }
          con.body = Code(
            'return $root$sharedPatchSuffix('
            '${fields.map((f) => '${_memberName(f.name)}: ${_memberName(f.name)}').join(', ')}'
            ');',
          );
        }),
      );

      // The root's shared fields, one abstract getter each. `PatchValue<V>`
      // carries V INCLUDING its nullability (`PatchValue<String?>` for
      // `String?`), so a nullable field can be set to null deliberately
      // instead of being indistinguishable from "unchanged".
      for (final field in fields) {
        c.methods.add(_patchValueGetter(field));
      }

      c.methods.add(_isEmptyGetter(fields));
      c.methods.add(_isNotEmptyGetter());
      c.methods.add(_changedPathsDeclaration());
      c.methods.add(_rootApplyMethod(root));
      c.methods.add(_rootComposeMethod(root));
      c.methods.add(_rootInvertMethod(root));
      c.methods.add(_rootToWireMethod(fields));
      c.methods.add(_rootToEnvelopeMethod(fields));
      c.methods.add(_rootDiffMethod(root, fields));
      c.methods.add(
        _rootFromWireMethod(root, fields, subtypeNames: subtypeNames),
      );
    });
  }

  /// Builds `<Root>SharedPatch`, the concrete patch `.shared(...)` returns.
  ///
  /// Its [applyMethodName] dispatches on the target's runtime type: each arm
  /// builds that subtype's patch from the shared fields and lets the subtype's
  /// own narrowing check run, so a mismatch is still loud.
  Class buildSharedClass({
    required String rootName,
    required List<NameTypeClassComment> fields,
    required List<String> subtypeNames,
    Map<String, Map<String, String>> subtypeFieldTypes = const {},
    Map<String, String> pointerConstNames = const {},
  }) {
    _requireSubtypes(subtypeNames);
    final root = _clean(rootName);
    final sharedName = '$root$sharedPatchSuffix';

    return Class((c) {
      c
        ..name = sharedName
        ..modifier = ClassModifier.final$
        ..extend = referType('${root}Patch');

      c.constructors.add(
        Constructor((con) {
          for (final field in fields) {
            con.optionalParameters.add(_fieldParameter(field));
            con.initializers.add(_fieldInitializer(field));
          }
        }),
      );

      for (final field in fields) {
        c.fields.add(_patchValueField(field, overridesRoot: true));
      }

      c.methods.add(_isEmptyGetter(fields));
      c.methods.add(_isNotEmptyGetter());
      c.methods.add(
        _changedPathsGetter(
          fields,
          entityName: root,
          overridesRoot: true,
          pointerConstNames: pointerConstNames,
        ),
      );
      c.methods.add(
        _sharedApplyMethod(root, fields, subtypeNames, subtypeFieldTypes),
      );
      c.methods.add(_concreteComposeMethod(root, fields, sharedName));
      c.methods.add(
        _concreteInvertMethod(
          root,
          fields,
          sharedName,
          entityName: root,
          guardKind: false,
        ),
      );
      c.methods.add(_concreteToWireMethod(fields));
      c.methods.add(
        _concreteToEnvelopeMethod(
          entityType: root,
          fields: fields,
          patchKind: 'shared',
        ),
      );
      c.methods.add(_sharedFromWireMethod(root, fields));
    });
  }

  /// Builds a concrete subtype patch [Class] spec that extends the root.
  ///
  /// Exposed separately so a caller can fold it into a library;
  /// [emitSubtypePatch] wraps it in formatted source.
  ///
  /// With [standalone] the class drops the `extends` edge and implements
  /// `ZorphyPatch<<Subtype>>` directly — the shape a hierarchy-less entity
  /// takes, where there is no root patch to extend. The `with<Name>` fluent
  /// builders are emitted either way: they are the surface
  /// `MockFixtureEmitter.samplePatch()` builds through (ISSUE-0223).
  Class buildSubtypeClass({
    required String subtypeName,
    required String rootName,
    required List<NameTypeClassComment> fields,
    required List<String> sharedFields,
    bool standalone = false,
    String? basePatchName,
    Map<String, String> pointerConstNames = const {},
  }) {
    final subtype = _clean(subtypeName);
    final root = _clean(rootName);
    final patchName = '${subtype}Patch';
    final shared = sharedFields.toSet();

    return Class((c) {
      c
        ..name = patchName
        ..modifier = ClassModifier.final$;
      if (standalone) {
        // No root patch exists to extend; the patch contract is satisfied
        // directly, which is also what makes the `isEmpty`/`isNotEmpty`
        // overrides below legal.
        c.implements.add(referType('ZorphyPatch<$subtype>'));
      } else {
        // A leaf under an abstract intermediate extends THAT intermediate's
        // patch, so the intermediate's fields are inherited; a leaf directly
        // under the root extends the root patch.
        c.extend = referType(basePatchName ?? '${root}Patch');
      }

      c.constructors.add(
        Constructor((con) {
          for (final field in fields) {
            con.optionalParameters.add(_fieldParameter(field));
            con.initializers.add(_fieldInitializer(field));
          }
        }),
      );

      for (final field in fields) {
        final isShared =
            shared.contains(field.name) ||
            shared.contains(_memberName(field.name));
        c.fields.add(_patchValueField(field, overridesRoot: isShared));
      }

      for (final field in fields) {
        c.methods.add(
          _fluentBuilder(patchName: patchName, field: field, fields: fields),
        );
      }

      c.methods.add(_isEmptyGetter(fields));
      c.methods.add(_isNotEmptyGetter());
      c.methods.add(
        _changedPathsGetter(
          fields,
          entityName: subtype,
          overridesRoot: true,
          pointerConstNames: pointerConstNames,
        ),
      );
      c.methods.add(_subtypeApplyMethod(subtype, fields));
      c.methods.add(
        _concreteComposeMethod(
          root,
          fields,
          patchName,
          // A standalone patch's own type would make the kind guard dead
          // code; the interface type keeps it live.
          parameterType: standalone ? 'ZorphyPatch<$subtype>' : null,
        ),
      );
      c.methods.add(
        _concreteInvertMethod(
          root,
          fields,
          patchName,
          entityName: subtype,
          // A standalone patch's `before` is already typed as the entity, so
          // the kind guard would be dead code.
          guardKind: !standalone,
        ),
      );
      c.methods.add(_concreteToWireMethod(fields));
      c.methods.add(
        _concreteToEnvelopeMethod(
          entityType: subtype,
          fields: fields,
          patchKind: subtype,
        ),
      );
      c.methods.add(_diffMethod(subtype, fields));
      c.methods.add(_subtypeFromWireMethod(subtype, root, fields, shared));
    });
  }

  /// The fluent builder for [field]: `with<Name>(value)` returns a NEW patch
  /// with every other field carried over and this one set.
  ///
  /// The patches are immutable values, so the builder is a copy-with rather
  /// than the mutating map write the legacy `PatchBase` surface uses; the
  /// call shape a consumer writes (`patch = patch.withId('…')`) is the same.
  Method _fluentBuilder({
    required String patchName,
    required NameTypeClassComment field,
    required List<NameTypeClassComment> fields,
  }) {
    final member = _memberName(field.name);
    final capitalized =
        member.substring(0, 1).toUpperCase() + member.substring(1);
    final args = <String>[
      for (final f in fields)
        f.name == field.name
            ? '${_memberName(f.name)}: PatchValue.set(value)'
            : '${_memberName(f.name)}: this.${_memberName(f.name)}',
    ];
    return Method((m) {
      m
        ..name = 'with$capitalized'
        ..returns = referType(patchName)
        ..requiredParameters.add(
          Parameter((p) {
            p
              ..name = 'value'
              ..type = referType(_concreteType(field.type));
          }),
        );
      m.body = Code('return $patchName(${args.join(', ')});');
    });
  }

  // ── shared member builders ──────────────────────────────────────────────

  /// The field's type as a CONCRETE, `$`-free spelling.
  ///
  /// `metadata.allFields` carries the interface's own declaration, so a nested
  /// value type arrives as `$DraftA`. A `PatchValue<$DraftA>` does not compile
  /// — `$`-classes are interfaces with no concrete getter — and its
  /// `valueOrNull` would be `$DraftA?`, so `apply` could not hand it to the
  /// concrete `copyWith(payload: …)` (`argument_type_not_assignable`, seen on
  /// the covariant_nested fixture). The generators that consume these specs
  /// all work in the concrete space, so the patch surface must too.
  static String _concreteType(String? type) =>
      helpers.replaceDollarTypesWithConcrete(type ?? '');

  /// Whether a declared field type is a collection compared by content
  /// (`List`/`Map`/`Set`). Dart compares collections by identity, so a
  /// content-equal copy with fresh allocations would otherwise record a
  /// spurious change and conflict with a concurrent genuine edit (#215).
  static bool _isCollectionType(String type) {
    final bare = type.replaceAll('?', '').trim();
    return bare.startsWith('List<') ||
        bare.startsWith('Map<') ||
        bare.startsWith('Set<');
  }

  /// Whether [field] is a non-nullable `List<E>` whose element type carries a
  /// stable identity, so its diff can be element-level (#1001).
  static bool _carriesListDelta(NameTypeClassComment field) {
    final type = _concreteType(field.type).trim();
    if (type.endsWith('?') || field.elementKey == null) return false;
    return _listElementType(type) != null;
  }

  /// Whether [field] is a non-nullable `Map<K, V>` (#1001).
  static bool _carriesMapDelta(NameTypeClassComment field) {
    final type = _concreteType(field.type).trim();
    if (type.endsWith('?') || !type.startsWith('Map<')) return false;
    final args = _typeArguments(type);
    return args != null && args.length == 2;
  }

  static bool _carriesDelta(NameTypeClassComment field) =>
      _carriesListDelta(field) || _carriesMapDelta(field);

  /// The key [field] takes on the patch wire: its declared override, else its
  /// Dart name (zorphy#1025).
  static String _wireKey(NameTypeClassComment field) =>
      field.wireName ?? field.name;

  /// The non-nullable element type of a non-nullable `List<E>`, or `null`.
  static String? _listElementType(String type) {
    final trimmed = type.trim();
    if (trimmed.endsWith('?') || !trimmed.startsWith('List<')) return null;
    final args = _typeArguments(trimmed);
    if (args == null || args.length != 1) return null;
    return args.single.endsWith('?') ? null : args.single;
  }

  /// The `final <member> = …` line a `diff` emits for [field].
  ///
  /// A delta-capable field is diffed into a [PatchValue.delta]: a keyed list
  /// through [ListPatchDelta.diffKeyed], a map through [MapPatchDelta.diff].
  /// Everything else keeps the wholesale [PatchValue.set] (#1001).
  String _diffLine(NameTypeClassComment field) {
    final member = _memberName(field.name);
    final type = _concreteType(field.type);
    final changed = _isCollectionType(type)
        ? '!zorphyCollectionEquals(previous.$member, next.$member)'
        : 'previous.$member != next.$member';
    final String value;
    if (_carriesListDelta(field)) {
      value =
          'PatchValue<$type>.delta(ListPatchDelta.diffKeyed('
          'previous.$member, next.$member, '
          'keyOf: (element) => element.${field.elementKey}))';
    } else if (_carriesMapDelta(field)) {
      value =
          'PatchValue<$type>.delta('
          'MapPatchDelta.diff(previous.$member, next.$member))';
    } else {
      value = 'PatchValue<$type>.set(next.$member)';
    }
    return 'final patch_$member = $changed '
        '? $value '
        ': const PatchValue<$type>.unchanged();';
  }

  /// One `copyWith` argument an `apply` writes for [field].
  ///
  /// [narrowedType] is the leaf's declared type when a shared/intermediate arm
  /// dispatches to a subtype that narrows the field: the delta's result is
  /// cast to it exactly like the set value is.
  String _applyArgument(NameTypeClassComment field, {String? narrowedType}) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      final value = narrowedType == null
          ? 'this.$name.valueOrNull'
          : 'this.$name.valueOrNull as $narrowedType';
      return '$name: this.$name.isUnchanged ? target.$name : $value,';
    }
    final delta = 'this.$name.deltaOrNull!.apply(target.$name)';
    final written = narrowedType == null ? delta : '$delta as $narrowedType';
    return '$name: this.$name.isUnchanged '
        '? target.$name '
        ': this.$name.isDelta '
        '? $written '
        ': this.$name.valueOrNull,';
  }

  /// One argument `compose` passes to the new patch for [field].
  String _composeArgument(NameTypeClassComment field) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      return '$name: next.$name.isUnchanged ? this.$name : next.$name';
    }
    return '$name: next.$name.isUnchanged '
        '? this.$name '
        ': next.$name.isSet '
        '? next.$name '
        ': this.$name.isUnchanged '
        '? next.$name '
        ': this.$name.isDelta '
        '? PatchValue.delta('
        'this.$name.deltaOrNull!.compose(next.$name.deltaOrNull!)) '
        ': PatchValue.set('
        'next.$name.deltaOrNull!.apply(this.$name.valueOrNull!))';
  }

  /// One argument `invert` passes to the new patch for [field].
  String _invertArgument(NameTypeClassComment field) {
    final name = _memberName(field.name);
    if (!_carriesDelta(field)) {
      return '$name: this.$name.isUnchanged '
          '? const PatchValue.unchanged() '
          ': PatchValue.set(before.$name)';
    }
    return '$name: this.$name.isUnchanged '
        '? const PatchValue.unchanged() '
        ': this.$name.isDelta '
        '? PatchValue.delta('
        'this.$name.deltaOrNull!.invert(before.$name)) '
        ': PatchValue.set(before.$name)';
  }

  /// The `toWire` lines for [field]: a whole-value set encodes as before, a
  /// delta encodes its ops with every element in its wire spelling (#1001).
  String _wireLines(NameTypeClassComment field) {
    final name = _memberName(field.name);
    final literal = dartStringLiteral(_wireKey(field));
    final set =
        'if (this.$name.isSet) '
        'wire[$literal] = '
        '${_wireEncodeExpression(field, 'this.$name.valueOrNull')};';
    if (_carriesListDelta(field)) {
      final element = _listElementType(_concreteType(field.type))!;
      final encoded = _encodeValue(element, 'element', field.enumElementTypes);
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as ListPatchDelta<$element>)'
          '.mapElements((element) => $encoded).toWire();';
    }
    if (_carriesMapDelta(field)) {
      final args = _typeArguments(_concreteType(field.type))!;
      final encodedKey = _encodeValue(args[0], 'key', field.enumElementTypes);
      final encodedValue = _encodeValue(
        args[1],
        'value',
        field.enumElementTypes,
      );
      return '$set '
          'if (this.$name.isDelta) wire[$literal] = '
          '(this.$name.deltaOrNull! as MapPatchDelta<${args[0]}, ${args[1]}>)'
          '.mapEntries('
          'key: (key) => $encodedKey, '
          'value: (value) => $encodedValue)'
          '.toWireSteps();';
    }
    return set;
  }

  /// The abstract `changedPaths` the sealed root declares, so a root-typed
  /// patch still reaches the element-level pointers (#1001).
  Method _changedPathsDeclaration() => Method((m) {
    m
      ..name = 'changedPaths'
      ..type = MethodType.getter
      ..returns = referType('Set<String>');
    m.annotations.add(refer('override'));
  });

  /// The `changedPaths` getter: each field's element pointers folded under
  /// its wire name, so a delta reports `/offers/offer-42` while a whole-value
  /// set reports `/offers` (#846, #1001).
  ///
  /// The field's head pointer is the `static const String <field>Pointer` the
  /// owning ENTITY declares — [pointerConstNames] is that allocation, published
  /// by `JsonPointerEmitter.pointerConstNames` — so a field carries exactly ONE
  /// `'/field'` literal in the generated library: the patch class reads the
  /// constant instead of re-emitting it (the `#802`/`#803` dedup, extended to
  /// the element pointers `#1001` added). A field the allocation does not name
  /// (an emitter driven without one) keeps the literal, which is why this
  /// stays byte-identical for a direct `emitStandalone`/`emitRoot` caller.
  Method _changedPathsGetter(
    List<NameTypeClassComment> fields, {
    required String entityName,
    required bool overridesRoot,
    Map<String, String> pointerConstNames = const {},
  }) => Method((m) {
    m
      ..name = 'changedPaths'
      ..type = MethodType.getter
      ..returns = referType('Set<String>');
    if (overridesRoot) m.annotations.add(refer('override'));
    final lines = <String>['final paths = <String>{};'];
    for (final field in fields) {
      // An ignored field is not on the wire, so it contributes no path.
      if (field.ignore) continue;
      final name = _memberName(field.name);
      final constant = pointerConstNames[field.name];
      final head = constant == null
          ? dartStringLiteral('/${_wireKey(field)}')
          : '$entityName.$constant';
      final tail = constant == null
          ? "'/${dartStringContents(_wireKey(field))}\$pointer'"
          : "'\${$entityName.$constant}\$pointer'";
      lines
        ..add('for (final pointer in this.$name.changedPaths) {')
        ..add('  paths.add(pointer.isEmpty ? $head : $tail);')
        ..add('}');
    }
    lines.add('return paths;');
    m.body = Code(lines.join('\n'));
  });

  Method _patchValueGetter(NameTypeClassComment field) => Method((m) {
    m
      ..name = _memberName(field.name)
      ..type = MethodType.getter
      ..returns = referType('PatchValue<${_concreteType(field.type)}>');
  });

  Field _patchValueField(
    NameTypeClassComment field, {
    required bool overridesRoot,
  }) => Field((f) {
    f
      ..name = _memberName(field.name)
      ..modifier = FieldModifier.final$
      ..type = referType('PatchValue<${_concreteType(field.type)}>');
    if (overridesRoot) f.annotations.add(refer('override'));
  });

  Parameter _fieldParameter(NameTypeClassComment field) => Parameter((p) {
    p
      ..name = _memberName(field.name)
      ..named = true
      ..defaultTo = const Code('const PatchValue.unchanged()')
      ..type = referType('PatchValue<${_concreteType(field.type)}>');
  });

  Code _fieldInitializer(NameTypeClassComment field) {
    final name = _memberName(field.name);
    return Code('$name = $name');
  }

  /// `bool get isEmpty` — every declared field is unchanged.
  Method _isEmptyGetter(List<NameTypeClassComment> fields) => Method((m) {
    m
      ..name = 'isEmpty'
      ..type = MethodType.getter
      ..returns = referType('bool');
    m.annotations.add(refer('override'));
    m.body = fields.isEmpty
        ? const Code('return true;')
        : Code(
            'return ${fields.map((f) => '${_memberName(f.name)}.isUnchanged').join(' && ')};',
          );
  });

  /// `bool get isNotEmpty` — the `ZorphyPatch` contract declares it alongside
  /// [isEmpty] with a default body, and an interface's default does NOT satisfy
  /// an implementor, so a concrete patch must restate it.
  Method _isNotEmptyGetter() => Method((m) {
    m
      ..name = 'isNotEmpty'
      ..type = MethodType.getter
      ..returns = referType('bool');
    m.annotations.add(refer('override'));
    m.body = const Code('return !isEmpty;');
  });

  /// The root's `apply`, abstract and covariant so subtypes may narrow it.
  Method _rootApplyMethod(String root) => Method((m) {
    m
      ..name = applyMethodName
      ..returns = referType(root)
      ..requiredParameters.add(_covariantTarget(root));
    m.annotations.add(refer('override'));
  });

  /// The root's `compose`, abstract. Takes the root patch so the whole
  /// hierarchy composes through one type.
  Method _rootComposeMethod(String root) => Method((m) {
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = true
            ..type = referType('${root}Patch');
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `invert`, abstract: it captures what it needs from a root.
  Method _rootInvertMethod(String root) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));
  });

  /// The root's `toWire`, abstract.
  Method _rootToWireMethod(List<NameTypeClassComment> fields) => Method((m) {
    m
      ..name = 'toWire'
      ..returns = referType('Map<String, Object?>');
    m.annotations.add(refer('override'));
  });

  /// The root's `toEnvelope`, abstract — every concrete patch answers with the
  /// envelope its own class name requires.
  Method _rootToEnvelopeMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toEnvelope'
          ..returns = referType('Map<String, Object?>')
          ..optionalParameters.add(
            Parameter((p) {
              p
                ..name = 'principalKey'
                ..named = true
                ..type = referType('Object?');
            }),
          );
      });

  /// The shared patch's `apply`: dispatch each concrete subtype to its own
  /// patch, so the target keeps its subtype and its own fields survive.
  Method _sharedApplyMethod(
    String root,
    List<NameTypeClassComment> fields,
    List<String> subtypeNames,
    Map<String, Map<String, String>> subtypeFieldTypes,
  ) => Method((m) {
    m
      ..name = applyMethodName
      ..returns = referType(root)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'target'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    final lines = <String>['if (isEmpty) return target;'];
    for (final subtypeName in subtypeNames) {
      final subtype = _clean(subtypeName);
      // Dispatch through `copyWith`, the one rebuild surface every generated
      // entity carries. Emitting `CirclePatch(...)` here would couple the root
      // to a class the root's own library may never declare — the analyze gate
      // emits roots alone, and #142 withholds sealing across libraries — so the
      // dispatch must survive a subtype patch that does not exist.
      lines.add('if (target is $subtype) {');
      // The patch carries the ROOT's declaration of each shared field, so a
      // covariant redeclaration (`$$Node.payload: $DraftA`,
      // `$Child.payload: $DraftB`) makes `valueOrNull` a `DraftA?` while this
      // arm's `copyWith(payload: …)` expects `DraftB?`. The subtype is known
      // HERE, so the narrowed type — when the subtype declares its own — is
      // what the write must cast to.
      lines.add('return target.copyWith(');
      for (final f in fields) {
        final narrowed = subtypeFieldTypes[subtype]?[f.name];
        // The entity parameter is named `target`: qualify the PATCH field
        // with `this` so a field named `target` is not shadowed by it.
        lines.add(
          '  ${_applyArgument(f, narrowedType: narrowed == null ? null : _concreteType(narrowed))}',
        );
      }
      lines.add(');');
      lines.add('}');
    }
    lines.add(
      'throw ArgumentError.value(target, \'target\', '
      '\'${root}Patch cannot apply to \${target.runtimeType}\');',
    );
    m.body = Code(lines.join('\n'));
  });

  /// The subtype's `apply`, narrowed to the subtype.
  Method _subtypeApplyMethod(
    String subtype,
    List<NameTypeClassComment> fields,
  ) => Method((m) {
    m
      ..name = applyMethodName
      ..returns = referType(subtype)
      ..requiredParameters.add(_covariantTarget(subtype));
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = const Code('return target;');
      return;
    }

    // Rebuild through the entity's own copyWith: the patch never mutates, and
    // an unchanged field keeps the target's value by not being passed.
    final lines = <String>[
      'if (isEmpty) return target;',
      'return target.copyWith(',
    ];
    for (final field in fields) {
      lines.add('  ${_applyArgument(field)}');
    }
    lines.add(');');
    m.body = Code(lines.join('\n'));
  });

  /// `static diff(previous, next)` for the ABSTRACT root patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// The sealed root patch is abstract and cannot be instantiated, so the diff
  /// builds the concrete `<Root>SharedPatch` (which IS a `<Root>Patch`): an
  /// O(1) `identical` fast path returns the empty shared patch, then each
  /// shared field is set only when it changed.
  Method _rootDiffMethod(String root, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(root)}Patch';
        final sharedName = '${_clean(root)}$sharedPatchSuffix';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(root);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(root);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $sharedName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $sharedName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });

  /// `static diff(previous, next)` for a concrete or standalone patch
  /// (ISSUE-0229, arrrrny/zorphy#229).
  ///
  /// An O(1) `identical` fast path returns the canonical empty patch, then
  /// each field is recorded only when it changed, so unchanged fields stay
  /// [PatchValue.unchanged] and never reach the wire. Every field is compared
  /// by value and the whole new value is set: the polymorphic patch carries a
  /// typed [PatchValue] per field, so a nested node, a list or a map is
  /// replaced wholesale rather than as a delta — the granular delta algebra
  /// lives on the legacy legacy patch emitter surface, whose field map is untyped.
  Method _diffMethod(String entityName, List<NameTypeClassComment> fields) =>
      Method((m) {
        final patchName = '${_clean(entityName)}Patch';
        m
          ..name = 'diff'
          ..static = true
          ..returns = referType(patchName);
        m.requiredParameters.addAll([
          Parameter((p) {
            p
              ..name = 'previous'
              ..type = referType(entityName);
          }),
          Parameter((p) {
            p
              ..name = 'next'
              ..type = referType(entityName);
          }),
        ]);
        final lines = <String>[
          'if (identical(previous, next)) return $patchName();',
        ];
        final args = <String>[];
        for (final field in fields) {
          lines.add(_diffLine(field));
          final member = _memberName(field.name);
          args.add('$member: patch_$member');
        }
        lines.add('return $patchName(${args.join(', ')});');
        m.body = Code(lines.join('\n'));
      });

  /// `compose` for a concrete patch: `next`'s set fields win, this one's fill
  /// the rest. Kinds must match — merging a sibling subtype's patch, or a
  /// subtype patch into a shared one, would silently drop the other side's
  /// subtype-only fields.
  ///
  /// [parameterType] is the root patch for a hierarchy leaf (the guard then
  /// narrows it) and `ZorphyPatch<<Subtype>>` for a standalone patch, whose
  /// own type would make the guard dead code.
  Method _concreteComposeMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    String? parameterType,
  }) => Method((m) {
    final nextType = parameterType ?? '${root}Patch';
    m
      ..name = 'compose'
      ..returns = referType('${root}Patch')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'next'
            ..covariant = parameterType == null
            ..type = referType(nextType);
        }),
      );
    m.annotations.add(refer('override'));

    // `next` is statically the ROOT patch (or `ZorphyPatch<T>` for a
    // standalone patch). The type guard is what promotes it for the fields
    // below, and it is also the loud failure every concrete patch needs:
    // composing a SIBLING's patch would silently drop that sibling's fields,
    // and a shared patch composed with a SUBTYPE patch would drop the
    // subtype's own fields the same way. The guard fires for both directions,
    // so neither is a silent data loss.
    //
    // For a standalone patch the guard must run BEFORE `return next`: `next`
    // is the interface type there, so the identity-law line only type-checks
    // once the guard has promoted it.
    final guard = <String>[
      'if (next is! $selfName) {',
      '  throw ArgumentError.value(next, \'next\', '
          '\'$selfName cannot compose \${next.runtimeType}\');',
      '}',
    ];
    final lines = <String>['if (next.isEmpty) return this;'];
    if (parameterType != null) lines.addAll(guard);
    lines.add('if (isEmpty) return next;');
    if (parameterType == null) lines.addAll(guard);
    if (fields.isEmpty) {
      lines.add('return this;');
    } else {
      final args = fields.map(_composeArgument).join(', ');
      lines.add('return $selfName($args);');
    }
    m.body = Code(lines.join('\n'));
  });

  /// `invert` for a concrete patch: the prior value of every field it sets.
  ///
  /// The parameter stays ROOT-typed — it is what the contract declares, and a
  /// covariance-narrowed version would not be a valid override — while the
  /// return type narrows to the concrete patch, which IS covariant.
  Method _concreteInvertMethod(
    String root,
    List<NameTypeClassComment> fields,
    String selfName, {
    required String entityName,
    required bool guardKind,
  }) => Method((m) {
    m
      ..name = 'invert'
      ..returns = referType(selfName)
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'before'
            ..type = referType(root);
        }),
      );
    m.annotations.add(refer('override'));

    if (fields.isEmpty) {
      m.body = const Code('return this;');
      return;
    }

    // `before` is statically the ROOT; promote it to this patch's own entity
    // so subtype-only fields resolve. A wrong-element call must fail loudly.
    // The shared patch reads only root fields, so its parameter needs no
    // narrowing; a subtype patch guards the element kind so a sibling's prior
    // value is never read off a mismatched entity.
    final shared = <String>[];
    if (guardKind) {
      shared.add('if (before is! $entityName) {');
      shared.add(
        '  throw ArgumentError.value(before, \'before\', '
        '\'$selfName cannot invert \${before.runtimeType}\');',
      );
      shared.add('}');
    }
    final args = fields.map(_invertArgument).join(', ');
    m.body = Code([...shared, 'return $selfName($args);'].join('\n'));
  });

  /// `toWire` for a concrete patch: only the fields it actually sets.
  Method _concreteToWireMethod(List<NameTypeClassComment> fields) =>
      Method((m) {
        m
          ..name = 'toWire'
          ..returns = referType('Map<String, Object?>');
        m.annotations.add(refer('override'));

        if (fields.isEmpty) {
          m.body = const Code('return const {};');
          return;
        }

        final lines = <String>['final wire = <String, Object?>{};'];
        for (final field in fields) {
          if (field.ignore) continue;
          lines.add(_wireLines(field));
        }
        lines.add('return wire;');
        m.body = Code(lines.join('\n'));
      });

  Parameter _covariantTarget(String type) => Parameter((p) {
    p
      ..name = 'target'
      ..covariant = true
      ..type = referType(type);
  });

  /// The root's `static fromWire(raw)` — dispatch on the envelope's
  /// `patchKind` (ISSUE-017).
  ///
  /// The root patch is ABSTRACT, so it can build no instance of its own: a
  /// decode reads `patchKind` and builds the concrete patch that answers to
  /// it. `shared` is the hierarchy's own [sharedPatchSuffix] class.
  ///
  /// ## Why a subtype kind decodes onto the SHARED surface
  ///
  /// A generated library gives the sealed root [emitRoot]'s patch but gives
  /// each concrete leaf its own legacy emitter patch, and that one extends
  /// `PatchBase<Leaf, Leaf$>` — NOT the root patch. So a leaf patch is not a
  /// `RootPatch`, and a root-typed `fromWire` cannot return one; the
  /// polymorphism here is real only when [emitSubtypePatch] built the leaves,
  /// which the code generator does not do (the same constraint
  /// `_sharedApplyMethod` documents: dispatch must survive a subtype patch
  /// that does not exist).
  ///
  /// A subtype envelope therefore decodes onto the SHARED surface, and every
  /// op key that surface cannot express is a `FieldViolation` at
  /// `/ops/<field>` — never a silently dropped change. A caller that wants the
  /// subtype's own patch decodes the same `ops` through that subtype's
  /// `fromWire`, which legacy emitter emits for every concrete leaf.
  ///
  /// `entityType` is validated against the WHOLE hierarchy — the root name or
  /// any subtype — because a subtype patch names its own entity, and only a
  /// name outside the hierarchy is a decode error.
  Method _rootFromWireMethod(
    String root,
    List<NameTypeClassComment> fields, {
    required List<String> subtypeNames,
  }) => Method((m) {
    final patchName = '${root}Patch';
    final sharedName = '$root$sharedPatchSuffix';
    m
      ..name = 'fromWire'
      ..static = true
      ..returns = referType('ZorphyBoundaryResult<$patchName>')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );

    final cleanSubtypes = subtypeNames.map(_clean).toList();
    final kinds = ['shared', ...cleanSubtypes].join(', ');
    // Only an EMITTED subtype kind is valid: `hierarchy` also contains the root
    // name, which no patch ever emits as a patchKind (#215).
    final subtypeList =
        'const <String>[${cleanSubtypes.map((sub) => "'$sub'").join(', ')}]';
    final hierarchy =
        "const <String>['$root'"
        '${cleanSubtypes.map((s) => ", '$s'").join()}]';
    final sharedKeys = fields.map((f) => _memberName(f.name)).toList();
    final sharedKeyList =
        'const <String>['
        '${sharedKeys.map(dartStringLiteral).join(', ')}]';

    final lines = <String>[
      'final kind = ZorphyPatchWire.patchKindOf(raw);',
      'if (kind == null) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/$_patchKindKey', "
          "expected: 'String (one of: $kinds)', "
          'actual: ZorphyPatchWire.describe(null))]);',
      '}',
      'final hierarchy = $hierarchy;',
      'final entityType = ZorphyPatchWire.entityTypeOf(raw);',
      'if (entityType != null && !hierarchy.contains(entityType)) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/$_entityTypeKey', "
          "expected: 'one of: \${hierarchy.join(', ')}', "
          'actual: ZorphyPatchWire.describe(entityType))]);',
      '}',
      "final ops = ZorphyPatchWire.opsOf(raw, '', <FieldViolation>[]);",
      'if (ops == null) {',
      '  return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/$_opsKey', expected: 'Map<String, Object?>', "
          "actual: ZorphyPatchWire.describe(raw['$_opsKey']))]);",
      '}',
      "if (kind == 'shared' || $subtypeList.contains(kind)) {",
      // Shared-surface decode: the shared patch IS a root patch, and it is the
      // one concrete root-typed patch a generated library always declares.
      '  final prefix = ZorphyPatchWire.opsPathOf(raw);',
      '  final decoded = $sharedName.fromWire(ops);',
      // Unknown-key validation applies to EVERY kind, including shared: the
      // old early return let a shared envelope silently discard an op it
      // could not express (#215).
      '  final sharedKeys = $sharedKeyList;',
      '  final unknown = <FieldViolation>[];',
      '  for (final key in ops.keys) {',
      '    if (!sharedKeys.contains(key)) {',
      '      unknown.add(FieldViolation('
          "path: '\$prefix/\$key', "
          "expected: 'one of: \${sharedKeys.join(', ')}', "
          'actual: ZorphyPatchWire.describe(ops[key])));',
      '    }',
      '  }',
      // Prefix decoded field violations on BOTH kinds: a subtype field error
      // used to read `/readAt` beside `/ops/itemCount` (#215).
      '  return decoded.fold<ZorphyBoundaryResult<$patchName>>(',
      '    (value) => unknown.isEmpty',
      '        ? BoundaryOk<$patchName>(value)',
      '        : BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: unknown),",
      '    (error) => BoundaryErr<$patchName>('
          'targetType: error.targetType, '
          'violations: <FieldViolation>[...ZorphyPatchWire.prefix('
          'error.violations, prefix), ...unknown]),',
      '  );',
      '}',
      'return BoundaryErr<$patchName>('
          "targetType: '$patchName', violations: <FieldViolation>["
          'FieldViolation('
          "path: '/$_patchKindKey', "
          "expected: 'String (one of: $kinds)', "
          'actual: ZorphyPatchWire.describe(kind))]);',
    ];
    m.body = Code(lines.join('\n'));
  });

  /// A concrete subtype's `static fromWire(raw)` — its own ops map.
  Method _subtypeFromWireMethod(
    String subtype,
    String root,
    List<NameTypeClassComment> fields,
    Set<String> shared,
  ) => _concreteFromWire('${subtype}Patch', fields);

  /// The shared patch's `static fromWire(raw)` — the root fields' ops map.
  ///
  /// The root's `fromWire` dispatches `patchKind: 'shared'` here, so the
  /// shared patch has to be decodable on its own even though the sealed ROOT
  /// patch is what a caller usually holds.
  Method _sharedFromWireMethod(
    String root,
    List<NameTypeClassComment> fields,
  ) => _concreteFromWire('$root$sharedPatchSuffix', fields);

  /// The `fromWire` body both concrete patches share.
  ///
  /// Accepts the bare `toWire()` map and the envelope's `ops` alike, so the
  /// root's dispatch and a transport that already knows the kind both reach
  /// the same decode. A field absent from the map stays
  /// [PatchValue.unchanged]; a field present but corrupt is a violation and
  /// makes the whole result an error.
  Method _concreteFromWire(
    String patchName,
    List<NameTypeClassComment> fields,
  ) => Method((m) {
    m
      ..name = 'fromWire'
      ..static = true
      ..returns = referType('ZorphyBoundaryResult<$patchName>')
      ..requiredParameters.add(
        Parameter((p) {
          p
            ..name = 'raw'
            ..type = referType('Map<String, Object?>');
        }),
      );

    final lines = <String>['final violations = <FieldViolation>[];'];
    // `ops` is only read inside the per-field loop below; a field-less patch
    // would carry it unused (an `unused_local_variable` analyze warning).
    if (fields.isNotEmpty) {
      lines.add("final ops = ZorphyPatchWire.opsOf(raw, '', violations);");
      // The per-field read paths carry the envelope prefix, so a violation on
      // an envelope decode names `/ops/<field>` while a bare `toWire()` map
      // keeps `/<field>` (#284) — the same split legacy emitter already makes.
      lines.add("final prefix = ZorphyPatchWire.opsPathOf(raw);");
    }
    for (final field in fields) {
      if (field.ignore) continue;
      final name = _memberName(field.name);
      final declaredType = _concreteType(field.type);
      lines
        ..add('PatchValue<$declaredType>? ${name}Value;')
        ..add(
          'if (ops != null && ops.containsKey('
          '${dartStringLiteral(_wireKey(field))})) {',
        )
        ..add(
          '  final Object? rawValue = ZorphyPatchWire.fieldValue('
          'ops[${dartStringLiteral(_wireKey(field))}], '
          // The path is emitted source with a REAL `\$prefix` interpolation
          // and the escaped name beside it — the prefix is a generated local,
          // not a literal segment.
          "'\$prefix/${dartStringContents(_wireKey(field))}', violations);",
        )
        ..add(
          '  ${name}Value = '
          '${_wireDecodeExpression(field, 'rawValue', nome: name)};',
        )
        ..add('}');
    }
    final args = fields
        .map((f) {
          final name = _memberName(f.name);
          final declaredType = _concreteType(f.type);
          // An ignored field never declared a `<name>Value` local (the read
          // loop skips it), so it must not reference one here: it is simply
          // unchanged.
          if (f.ignore) {
            return '$name: const PatchValue<$declaredType>.unchanged()';
          }
          return '$name: ${name}Value ?? '
              'const PatchValue<$declaredType>.unchanged()';
        })
        .join(', ');
    lines
      ..add('if (violations.isNotEmpty) {')
      ..add(
        '  return BoundaryErr<$patchName>('
        "targetType: '$patchName', violations: violations);",
      )
      ..add('}')
      ..add('return BoundaryOk<$patchName>($patchName($args));');
    m.body = Code(lines.join('\n'));
  });

  String _wireEncodeExpression(NameTypeClassComment field, String value) {
    // The field's own enum type only describes a TOP-LEVEL enum; collection
    // elements arrive as `enumElementTypes` (issue #1002). `value` is
    // `valueOrNull`, hence always nullable, so the scalar arm keeps `?.`.
    // Name an enum by its IDENTIFIER, never the instance `name` member: an
    // enhanced enum may declare its own `name` field, which shadows the
    // `EnumName` extension for the concrete type while the decoder (an
    // `E extends Enum` type variable) resolves the extension. `EnumName`
    // explicit keeps both sides on the identifier (#1003). `$value` is a
    // getter expression, so it cannot be promoted by the null check.
    if (field.isEnum) {
      return '$value == null ? null : EnumName($value!).name';
    }
    // `value` is `valueOrNull`, so the top-level value is nullable even when
    // the field's declared type is not.
    return _encodeValue(
      _concreteType(field.type),
      value,
      field.enumElementTypes,
      valueNullable: true,
    );
  }

  /// The encode expression for one wire value of [type].
  ///
  /// [enumTypes] names every enum type reachable as this field's own type or
  /// as a collection element/value: an enum is a first-class recursive kind, so
  /// a `List<Status>` element encodes as its `.name` exactly like a scalar
  /// `Status` field does (issue #1002).
  ///
  /// [valueNullable] says the [value] expression itself is nullable
  /// (`valueOrNull` at the top level); nested values follow only their own
  /// declared type, so a non-nullable `List<int>` element is never handed a
  /// null-aware operator the analyzer would reject
  /// (`invalid_null_aware_operator`).
  String _encodeValue(
    String type,
    String value,
    Set<String> enumTypes, {
    bool valueNullable = false,
  }) {
    final trimmed = type.trim();
    final typeNullable = trimmed.endsWith('?');
    final nullable = valueNullable || typeNullable;
    final bang = nullable ? '?' : '';
    final bare = typeNullable
        ? trimmed.substring(0, trimmed.length - 1).trim()
        : trimmed;
    final args = _typeArguments(bare);
    if (args != null && bare.startsWith('List<') && args.length == 1) {
      final encoded = _encodeValue(args.single, 'element', enumTypes);
      return '$value$bang.map((element) => $encoded).toList()';
    }
    if (args != null && bare.startsWith('Set<') && args.length == 1) {
      final encoded = _encodeValue(args.single, 'element', enumTypes);
      // JSON has no Set: it travels as a List and the decode rebuilds it.
      return '$value$bang.map((element) => $encoded).toList()';
    }
    if (args != null && bare.startsWith('Map<') && args.length == 2) {
      final key = _encodeValue(args[0], 'key', enumTypes);
      final entry = _encodeValue(args[1], 'value', enumTypes);
      return '$value$bang.map((key, value) => MapEntry($key, $entry))';
    }
    if (enumTypes.contains(bare)) {
      // Same identifier-not-member rule as the scalar arm (#1003); `$value`
      // is a closure parameter here, so the null check promotes it.
      return nullable
          ? '$value == null ? null : EnumName($value).name'
          : 'EnumName($value).name';
    }
    // A nested Zorphy node travels as its own wire map, not as a live
    // instance: the patch's wire is the same transport the entity codec
    // writes, so a patch round-trips through `fromWire` (zorphy#1035).
    if (nodeTypes.contains(bare)) return '$value$bang.toWire()';
    if (bare == 'DateTime') return '$value$bang.toIso8601String()';
    return value;
  }

  static List<String>? _typeArguments(String type) {
    final open = type.indexOf('<');
    if (open < 0) return null;
    if (!type.endsWith('>')) return null;
    final inner = type.substring(open + 1, type.length - 1);
    final args = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < inner.length; i++) {
      final char = inner[i];
      if (char == '<') depth++;
      if (char == '>') depth--;
      if (char == ',' && depth == 0) {
        args.add(inner.substring(start, i).trim());
        start = i + 1;
      }
    }
    args.add(inner.substring(start).trim());
    return args;
  }

  /// The decode expression for one field's wire value.
  ///
  /// Every arm answers a `PatchValue<T>?`: `PatchValue.set(<decoded>)` on a
  /// clean read, `null` when the read recorded a violation.
  String _wireDecodeExpression(
    NameTypeClassComment field,
    String value, {
    required String nome,
  }) {
    final declared = _concreteType(field.type);
    // Strip only the OUTER nullable suffix: `List<int?>` / `Map<String, int?>`
    // must keep their nullable element/value types so a valid `[null]` patch
    // decodes instead of failing the `as<int>` cast. A deliberate field clear
    // is still handled by the outer-null branch below (#215).
    final bare = declared.endsWith('?')
        ? declared.substring(0, declared.length - 1).trim()
        : declared;
    // The read path carries the envelope prefix (`$prefix/<field>`), so an
    // envelope decode reports `/ops/<field>` and a bare patch `/<field>` (#284).
    // The literal is composed here rather than through [_literal]: `$prefix`
    // must stay a REAL interpolation (the generated local), while the name
    // segment is escaped so a `$`-bearing field does not open a second one
    // (zorphy#534). `_literal` would re-escape the backslash.
    final path = "'\$prefix/${dartStringContents(_wireKey(field))}'";
    // The field's own enum type (top-level) plus every enum reachable as a
    // collection element/value (issue #1002) is what makes an enum a
    // first-class recursive wire kind on the decode path too.
    final enumTypes = <String>{
      if (field.isEnum) _concreteType(field.type).replaceAll('?', '').trim(),
      ...field.enumElementTypes,
    };
    // A delta-capable field is shape-discriminated: a list travels as a bare
    // array (whole value) or an `{'ops': [...]}` map (delta), a map as a map
    // (whole value) or a bare step list (delta). Both shapes decode through
    // the same codecs the standalone deltas use (#1001).
    if (_carriesListDelta(field)) {
      final element = _listElementType(declared)!;
      final read = _readValue(element, 'element', 'elementPath', enumTypes);
      return '(() { '
          'if ($value is List) { '
          'final decoded = ZorphyPatchWire.listValue<$element>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $read); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.set(decoded); '
          '} '
          'if ($value is Map) { '
          'final decoded = ZorphyPatchWire.listDelta<$element>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $read); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.delta(decoded); '
          '} '
          'violations.add(FieldViolation(path: $path, '
          "expected: 'List<Object?> or a list delta', "
          'actual: ZorphyPatchWire.describe($value))); '
          'return null; })()';
    }
    if (_carriesMapDelta(field)) {
      final args = _typeArguments(declared)!;
      final readKey = _readValue(args[0], 'key', 'keyPath', enumTypes);
      final readValue = _readValue(args[1], 'entry', 'entryPath', enumTypes);
      return '(() { '
          'if ($value is Map) { '
          'final decoded = ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $readKey, '
          'decodeValue: (entry, entryPath, violations) => $readValue); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.set(decoded); '
          '} '
          'if ($value is List) { '
          'final decoded = ZorphyPatchWire.mapDelta<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $readKey, '
          'decodeValue: (entry, entryPath, violations) => $readValue); '
          'return decoded == null '
          '? null '
          ': PatchValue<$declared>.delta(decoded); '
          '} '
          'violations.add(FieldViolation(path: $path, '
          "expected: 'Map<Object?, Object?> or a map delta', "
          'actual: ZorphyPatchWire.describe($value))); '
          'return null; })()';
    }
    final read = _readValue(bare, value, path, enumTypes);
    // A local is what promotes: `switch` over a nullable result does not
    // narrow the binder itself, and `PatchValue.set` needs the non-null value.
    // A nullable declared type with an explicit null is a CLEAR, not a failed
    // read: `nullable: true` alone cannot distinguish the two (#215).
    final local = '${nome}Decoded';
    final nullable = declared.endsWith('?');
    // Emit the branch for a nullable declaration OR a top-level `dynamic`
    // field: `dynamic` admits null, so an explicit null is a deliberate
    // set-to-null, not a failed read. Without this the null falls through to
    // the sentinel below and `_concreteFromWire` substitutes
    // `PatchValue.unchanged()`, dropping the clear (#433). A constant-false
    // `if` still type-checks its body and records dead code in analysis.
    final nullBranch = (nullable || declared == 'dynamic')
        ? 'if ($value == null) return PatchValue<$declared>.set(null); '
        : '';
    return '(() { $nullBranch'
        'final $local = $read; '
        'return $local == null '
        '? null '
        ': PatchValue<$declared>.set($local); })()';
  }

  String _readValue(
    String type,
    String value,
    String path,
    Set<String> enumTypes,
  ) {
    if (type.endsWith('?')) {
      final bare = type.substring(0, type.length - 1).trim();
      return '($value == null ? null : '
          '${_readValue(bare, value, path, enumTypes)})';
    }
    if (enumTypes.contains(type)) {
      return 'ZorphyPatchWire.enumByName<$type>('
          '$type.values, $value, $path, violations)';
    }
    final args = _typeArguments(type);
    if (args != null && type.startsWith('List<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)';
    }
    if (args != null && type.startsWith('Set<') && args.length == 1) {
      final element = _readValue(
        args.single,
        'element',
        'elementPath',
        enumTypes,
      );
      return 'ZorphyPatchWire.listValue<${args.single}>('
          '$value, $path, violations, '
          '(element, elementPath, violations) => $element)?.toSet()';
    }
    if (args != null && type.startsWith('Map<') && args.length == 2) {
      final key = _readValue(args[0], 'key', 'keyPath', enumTypes);
      final entry = _readValue(args[1], 'entry', 'entryPath', enumTypes);
      return 'ZorphyPatchWire.mapValue<${args[0]}, ${args[1]}>('
          '$value, $path, violations, '
          'decodeKey: (key, keyPath, violations) => $key, '
          'decodeValue: (entry, entryPath, violations) => $entry)';
    }
    // A nested Zorphy node decodes through ITS OWN boundary codec, exactly
    // like the entity decoder: the wire carries a map, never a live instance,
    // so `as<T>` would always be a violation (zorphy#1035). The nested
    // decode's violations are re-pathed under this field's pointer.
    if (nodeTypes.contains(type)) {
      return '(() { '
          'final map = ZorphyPatchWire.asObject($value, $path, violations); '
          'return map == null '
          '? null '
          ': $type.fromWire(map).fold<$type?>('
          '(decoded) => decoded, '
          '(error) { violations.addAll('
          'ZorphyPatchWire.prefix(error.violations, $path)); '
          'return null; }); })()';
    }
    if (type == 'DateTime') {
      return 'ZorphyPatchWire.asDateTime($value, $path, violations)';
    }
    if (type == 'double') {
      return 'ZorphyPatchWire.asDouble($value, $path, violations)';
    }
    if (type == 'num') {
      return 'ZorphyPatchWire.asNum($value, $path, violations)';
    }
    // `dynamic` admits null (e.g. a `Map<String, dynamic>` value or a
    // `List<dynamic>` element may legally be null), so the boundary read must
    // not record a violation for it — pass `nullable: true` (#433).
    if (type == 'dynamic') {
      return 'ZorphyPatchWire.as<dynamic>($value, $path, violations, '
          'nullable: true)';
    }
    return 'ZorphyPatchWire.as<$type>($value, $path, violations)';
  }

  /// `toEnvelope()` — the polymorphic envelope a concrete patch travels in.
  ///
  /// `entityType` names the ENTITY the ops belong to and `patchKind` names the
  /// discriminator a receiver dispatches on: `shared` for the hierarchy-wide
  /// patch, the subtype name for a narrowing one. The two differ on purpose —
  /// a subtype patch is still about that subtype's entity, while `shared` is
  /// the only kind that is not an entity name.
  Method _concreteToEnvelopeMethod({
    required String entityType,
    required List<NameTypeClassComment> fields,
    required String patchKind,
  }) => Method((m) {
    m
      ..name = 'toEnvelope'
      ..returns = referType('Map<String, Object?>')
      ..optionalParameters.add(
        Parameter((p) {
          p
            ..name = 'principalKey'
            ..named = true
            ..type = referType('Object?');
        }),
      );
    // The principal key is caller-supplied transport metadata: a name-only
    // patch cannot know which row it targets, and no ID edit is synthesized
    // into ops (#215).
    m.body = Code(
      'return <String, Object?>{'
      "'$_entityTypeKey': '$entityType', "
      "'$_patchKindKey': '$patchKind', "
      "'$_principalKeyKey': principalKey, "
      "'$_opsKey': toWire(),"
      '};',
    );
  });

  /// The envelope key naming the entity (or hierarchy root) type.
  static const String _entityTypeKey = 'entityType';

  /// The envelope key naming which patch class the ops belong to.
  static const String _patchKindKey = 'patchKind';

  /// The envelope key carrying a patch's own `toWire()` map.
  static const String _opsKey = 'ops';

  /// The envelope key carrying the principal key of the targeted row.
  static const String _principalKeyKey = 'principalKey';

  /// Rejects a field whose name is an envelope key: a bare `toWire()` map and
  /// an envelope share one key namespace, so such a field would be misread as
  /// metadata (#215). Refusing it at generation time keeps the wire contract
  /// unambiguous instead of failing silently at decode time.
  static void _requireNoReservedFields(List<NameTypeClassComment> fields) {
    for (final field in fields) {
      final wire = _wireKey(field);
      final member = wire.startsWith('_') ? wire.substring(1) : wire;
      if (ZorphyPatchWire.reservedEnvelopeKeys.contains(member)) {
        throw ArgumentError.value(
          member,
          'fields',
          'is a reserved patch envelope key '
              '(${ZorphyPatchWire.reservedEnvelopeKeys.join(', ')}) '
              'and cannot be a patch field',
        );
      }
    }
  }

  static void _requireSubtypes(List<String> subtypeNames) {
    if (subtypeNames.isEmpty) {
      throw ArgumentError.value(
        subtypeNames,
        'subtypeNames',
        'a polymorphic root patch needs at least one concrete subtype to '
            'dispatch to — a root with none can never be applied',
      );
    }
  }

  static String _clean(String name) => name.replaceAll(r'$', '');

  static String _memberName(String name) =>
      name.startsWith('_') ? name.substring(1) : name;
}
