/// Class builders for the root patch and its shared patch.
///
/// Part of `polymorphic_patch_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_patch_emitter.dart';

extension PolymorphicPatchClassBuilders on PolymorphicPatchEmitter {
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
            ..name = PolymorphicPatchEmitter.sharedConstructorName
            ..factory = true;
          for (final field in fields) {
            con.optionalParameters.add(_fieldParameter(field));
          }
          con.body = Code(
            'return $root${PolymorphicPatchEmitter.sharedPatchSuffix}('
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
  /// Its [PolymorphicPatchEmitter.applyMethodName] dispatches on the target's runtime type: each arm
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
    final sharedName = '$root${PolymorphicPatchEmitter.sharedPatchSuffix}';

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
}
