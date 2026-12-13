/// The concrete subtype patch builder.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension PolymorphicPatchSubtypeStage on PolymorphicPatchEmitter {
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
}
