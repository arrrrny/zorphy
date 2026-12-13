/// Emit stage: the public emit entry points that assemble a patch surface
/// from the class builders.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension PolymorphicPatchEmitStage on PolymorphicPatchEmitter {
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
    return PolymorphicPatchEmitter._emit([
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
  /// subtype's patch behind one type, and narrows [PolymorphicPatchEmitter.applyMethodName] to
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
    return PolymorphicPatchEmitter._emit([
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
    return PolymorphicPatchEmitter._emit([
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
  /// no `copyWith`, so its [PolymorphicPatchEmitter.applyMethodName] dispatches to the concrete leaves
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
    return PolymorphicPatchEmitter._emit([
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
}
