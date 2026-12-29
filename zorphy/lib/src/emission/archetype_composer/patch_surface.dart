part of '../archetype_composer.dart';

extension _ArchetypePatchSurface on ArchetypeComposer {
  /// The patch surface of one `@ZorphyEntity` hierarchy (ISSUE-0223).
  ///
  /// `MockFixtureEmitter.samplePatch()` builds through `<Name>Patch` fluent
  /// builders, so the composed library must carry them:
  ///
  /// - a hierarchy emits the sealed `<Root>Patch` + `<Root>SharedPatch` and
  ///   one concrete `<Leaf>Patch` per concrete leaf (each extends the root
  ///   patch, so the root mock's delegation to a leaf patch type-checks);
  /// - a standalone entity (no subtypes) emits a single concrete
  ///   `<Name>Patch` implementing `ZorphyPatch<<Name>>` — there is no root
  ///   patch to extend;
  /// - an abstract intermediate emits its own `<Intermediate>Patch` class:
  ///   it extends the nearest patch base (root or intermediate) and declares
  ///   the intermediate's reachable fields, so those fields are patchable
  ///   through the intermediate surface and leaves below extend IT.
  String _emitEntityPatches(
    ZorphyNodeIr root,
    PolymorphicIr ir, {
    required ZorphyEmitter emitter,
    Set<String> nodeTypes = const {},
    Map<String, Map<String, String>> pointerConstNames = const {},
    Set<String>? localQualNames,
  }) {
    final patchEmitter = PolymorphicPatchEmitter.withEmitter(
      emitter,
      nodeTypes: nodeTypes,
    );
    // A generic entity has no compilable patch surface: `T` would be an
    // unbound type parameter in `BoxPatch` and in `ZorphyPatch<Box>`. Fail
    // closed the same way `MockFixtureEmitter` does for generic nodes — that
    // emitter skips the node entirely, so no `samplePatch()` will reference a
    // patch we did not emit.
    if (root.typeParameters.isNotEmpty) return '';
    // A childless root is its own concrete leaf (the resolver's rule), so
    // "standalone" is read off the ROOT, not off a leaf walk — a walk would
    // answer `[root]` and emit a hierarchy whose one subtype patch extends
    // itself.
    if (root.isConcreteLeaf) {
      return patchEmitter.emitStandalone(
        name: root.cleanName,
        fields: _patchFields(root.fields, ir),
        pointerConstNames: pointerConstNames[nodeMapKey(root)] ?? const {},
      );
    }
    final allLeaves = _concreteLeaves(root);
    if (allLeaves.isEmpty) return '';
    // #1400 review: filter the patch surface to the types this library
    // declares — a cross-library descendant is emitted in its own part, and
    // naming it here would make the generated part fail analysis. A root
    // whose leaves are all foreign emits no patch in this part (fail closed,
    // never naming a foreign type); its mock carries no samplePatch either,
    // so nothing references a missing patch.
    final leaves = localQualNames == null
        ? allLeaves
        : allLeaves
              .where((l) => localQualNames.contains(l.qualifiedName))
              .toList();
    if (leaves.isEmpty) return '';

    final fragments = <String>[
      patchEmitter.emitRoot(
        rootName: root.cleanName,
        fields: _patchFields(root.fields, ir),
        pointerConstNames: pointerConstNames[nodeMapKey(root)] ?? const {},
        subtypeNames: [for (final leaf in leaves) leaf.cleanName],
        subtypeFieldTypes: {
          for (final leaf in leaves)
            leaf.cleanName: {
              // The full inherited payload, not just the leaf's own fields:
              // the shared `apply` arm writes every field it maps, including
              // ones a leaf inherits without redeclaring. `_payloadFields`
              // keeps the nearest declaration of a name, so a narrowed
              // inherited type wins and `apply` type-checks against the
              // leaf's `copyWith`.
              for (final field in _payloadFields(leaf))
                field.name: field.emitsQuestionMark
                    ? '${field.type}?'
                    : field.type,
            },
        },
      ),
    ];

    final rootFieldNames = [for (final field in root.fields) field.name];

    // Emit the patch surface depth-first. Each level carries the patch base its
    // children extend (the root patch at the top, the nearest intermediate
    // patch below) and the field names declared at or above it (so a child
    // marks those `@override`). An abstract intermediate gets a REAL patch
    // class carrying its own fields — not a typedef alias — so its fields are
    // patchable through the intermediate surface (#229 §3).
    void walk(
      ZorphyNodeIr node,
      String basePatchName,
      List<String> inheritedFieldNames,
    ) {
      for (final child in node.directSubTypes) {
        if (child.typeParameters.isNotEmpty) continue;
        final isLocal =
            localQualNames == null ||
            localQualNames.contains(child.qualifiedName);
        if (!isLocal) {
          // Cross-library intermediate: its patch is emitted in its own part
          // and is not nameable here. Recurse into it keeping the nearest
          // LOCAL patch base so a local leaf below it extends that base once —
          // never dropped and never re-rooted standalone — preserving the
          // descendant's patch ancestry across the foreign intermediate
          // (review finding #1391).
          walk(child, basePatchName, inheritedFieldNames);
          continue;
        }
        final childPatchName = '${child.cleanName}Patch';
        final childOwnNames = [for (final field in child.fields) field.name];
        final childInherited = [...inheritedFieldNames, ...childOwnNames];
        if (child.isConcreteLeaf) {
          fragments.add(
            patchEmitter.emitSubtypePatch(
              subtypeName: child.cleanName,
              rootName: root.cleanName,
              fields: _patchFields(_payloadFields(child), ir),
              sharedFields: inheritedFieldNames,
              basePatchName: basePatchName,
              pointerConstNames:
                  pointerConstNames[nodeMapKey(child)] ?? const {},
            ),
          );
        } else {
          // A real intermediate patch: it extends the nearest patch base and
          // carries the intermediate's own fields, and the leaves below extend
          // IT. `apply` dispatches to those leaves through their `copyWith`.
          // #1400 review: only this library's leaves are named here.
          final childLeaves = localQualNames == null
              ? _concreteLeaves(child)
              : _concreteLeaves(child)
                    .where((l) => localQualNames.contains(l.qualifiedName))
                    .toList();
          fragments.add(
            patchEmitter.emitIntermediatePatch(
              name: child.cleanName,
              rootName: root.cleanName,
              basePatchName: basePatchName,
              fields: _patchFields(_payloadFields(child), ir),
              sharedFields: inheritedFieldNames,
              pointerConstNames:
                  pointerConstNames[nodeMapKey(child)] ?? const {},
              leafNames: [for (final leaf in childLeaves) leaf.cleanName],
              leafFieldTypes: {
                for (final leaf in childLeaves)
                  leaf.cleanName: {
                    // The leaf's OWN payload, not the intermediate's: the
                    // intermediate `apply` dispatches through each leaf's
                    // `copyWith`, so a leaf that covariantly narrows an
                    // inherited field must be cast to ITS declared type —
                    // the same rule `_sharedApplyMethod` follows for the
                    // root's shared patch.
                    for (final field in _payloadFields(leaf))
                      field.name: field.emitsQuestionMark
                          ? '${field.type}?'
                          : field.type,
                  },
              },
            ),
          );
          walk(child, childPatchName, childInherited);
        }
      }
    }

    walk(root, '${root.cleanName}Patch', rootFieldNames);
    return fragments.join('\n\n');
  }
}
