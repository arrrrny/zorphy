import 'package:code_builder/code_builder.dart';
import 'package:zorphy_annotation/zorphy.dart' show ZorphyPatchWire;

import '../ast/type_ref.dart';
import '../common/name_type.dart';
import '../emission/emitter.dart';
import '../helpers.dart' as helpers;
import 'emission_name_helpers.dart';

part 'polymorphic_patch_emitter/member_stage.dart';
part 'polymorphic_patch_emitter/wire_stage.dart';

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
}
