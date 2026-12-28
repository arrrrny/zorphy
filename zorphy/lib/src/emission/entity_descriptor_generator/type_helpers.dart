/// Descriptor interface/type and pointer helpers.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _EntityDescriptorTypes on EntityDescriptorGenerator {
  /// A node is emittable when it can carry the descriptor the generator
  /// describes: a non-generic `@ZorphyEntity` root with a principal key, or a
  /// non-generic `@ZorphyValue` node (arrrrny/zorphy#1167).
  ///
  /// Entity: a root's patch is SELF-TYPED: `<Root>Patch` implements
  /// `ZorphyPatch<<Root>>` and its static `diff` returns `<Root>Patch`, so the
  /// descriptor's `diff`/`applyPatch` type-check at `ZorphyPatch<<Root>>`. A
  /// hierarchy LEAF's patch extends the root patch (`<Leaf>Patch` extends
  /// `<Root>Patch`), so it is a `ZorphyPatch<<Root>>`, NOT a
  /// `ZorphyPatch<<Leaf>>` — a leaf descriptor could not return one. An
  /// abstract intermediate's patch is a typedef with no reachable static
  /// `diff`. Both are excluded; a generic container is parameterised by the
  /// root type it stores anyway. Intents carry no patch.
  ///
  /// Value: there is no patch to constrain it, so every node of a plain value
  /// hierarchy qualifies. A `@ZorphyUnion` lowers to the value archetype but
  /// implements `ZorphyUnionBase`, and the value descriptor is bound to
  /// `ZorphyValueBase`. A generic node (or one below a generic ancestor) is
  /// skipped: its static `fromWire` re-declares the type parameters, and the
  /// descriptor's zero-argument `fromWire` cannot supply the decoders. A node
  /// ABOVE a generic descendant is skipped too: the rebuild switch omits that
  /// descendant (its type parameters are not nameable in the descriptor), so a
  /// field write on one would silently return the unchanged entity instead of
  /// applying the value or failing (review finding on arrrrny/zorphy#1168).
  bool _emittable(ZorphyNodeIr node) {
    if (node.typeParameters.isNotEmpty) return false;
    if (node.archetype == ArchetypeKind.entity) {
      return node.superTypes.isEmpty &&
          node.principalKeyFields.isNotEmpty &&
          _hasLocalPatch(node);
    }
    if (node.archetype == ArchetypeKind.value) {
      return !node.isUnion &&
          node.superTypes.every(
            (ancestor) => ancestor.typeParameters.isEmpty,
          ) &&
          !_omitsGenericLeaf(node);
    }
    return false;
  }

  /// The descriptor interface a node's generated class implements.
  ///
  /// [ZorphySingleKeyDescriptor] for the `principalKey: #id` form — it keeps
  /// the scalar accessors — and [ZorphyEntityDescriptor] for a COMPOSITE one,
  /// where those accessors do not exist at all (issue #843).
  String _descriptorInterface(ZorphyNodeIr node) =>
      node.principalKeyFields.length == 1
      ? 'ZorphySingleKeyDescriptor'
      : 'ZorphyCompositeKeyDescriptor';

  /// The descriptor interface a node's generated class implements, type
  /// arguments included.
  ///
  /// A value takes the identity-free family interface (arrrrny/zorphy#1167).
  /// An entity keeps its key narrowing: a SCALAR identity stays
  /// `ZorphySingleKeyDescriptor<Name>`; a composite one names its generated
  /// key record (`ZorphyCompositeKeyDescriptor<Name, NameKey>`), which is what
  /// narrows `decodeKey` to the typed identity (zorphy#997).
  String _descriptorType(ZorphyNodeIr node) {
    final name = node.cleanName;
    if (node.archetype == ArchetypeKind.value) {
      return 'ZorphyValueDescriptor<$name>';
    }
    return node.principalKeyFields.length == 1
        ? '${_descriptorInterface(node)}<$name>'
        : '${_descriptorInterface(node)}<$name, ${name}Key>';
  }

  /// Whether [node] can carry an emitted patch: a concrete leaf (its own
  /// standalone patch) or a root with at least one local concrete leaf (so
  /// patch_surface.dart emits `<Root>Patch`). A root whose leaves are all
  /// foreign has no patch in this part, so it must not get a descriptor that
  /// references `<Root>Patch` — that would leave the decoder referencing an
  /// undefined class and the parent part would not compile (review finding
  /// #1391: coordinate patch omission with descriptor capability).
  bool _hasLocalPatch(ZorphyNodeIr node) {
    if (node.isConcreteLeaf) return true;
    // The patch walk emits only the leaves [_concreteLeavesBelow] names (it
    // prunes generic children), so the descriptor must gate on that same set —
    // using allConcreteLeaves admits a root whose only local leaf sits under a
    // generic node, emitting a descriptor for a patch that was never emitted
    // (review finding #1391). Single library: true only when the patch walk names a leaf, else
    // the same missing-patch case would remain.
    final leaves = _concreteLeavesBelow(node);
    final local = localQualNames;
    final hasVisibleLocalLeaf = local == null
        ? leaves.isNotEmpty
        : leaves.any(
            (leaf) =>
                leaf.typeParameters.isEmpty && local.contains(leaf.qualifiedName),
          );
    if (hasVisibleLocalLeaf) return true;
    // No patch-walk-visible local leaf. Two cases: (a) the whole subtree is
    // generic — no non-generic leaf anywhere — so the root's own patch is
    // self-contained and emitted and the root IS emittable (an all-generic
    // root's descriptor diff delegates to <Root>Patch.diff / SlicePatch.diff);
    // or (b) a non-generic leaf sits under a generic node and the patch walk
    // pruned it (#1391) — that patch was never emitted, so skip the descriptor.
    return !_hasNonGenericLeafAnywhere(node);
  }

  /// Whether [node]'s whole subtree — descending through generic nodes too —
  /// contains any non-generic concrete leaf. Contrast with
  /// [_concreteLeavesBelow], which prunes generic branches: this finds the
  /// #1391 case (a non-generic leaf hidden under a generic node, pruned from
  /// the patch walk) versus a genuinely all-generic root (no non-generic leaf
  /// anywhere, so the root patch is self-contained and the root is emittable).
  bool _hasNonGenericLeafAnywhere(ZorphyNodeIr node) {
    if (node.isConcreteLeaf && node.typeParameters.isEmpty) return true;
    for (final child in node.directSubTypes) {
      if (_hasNonGenericLeafAnywhere(child)) return true;
    }
    return false;
  }

  /// The JSON-Pointer expression a key violation reports for [field]: the
  /// `static const String <field>Pointer` the entity class declares when the
  /// allocation names one, else the `'/field'` literal.
  ///
  /// Both spellings are compile-time constants, so the `const FieldViolation(…)`
  /// `validateKey` emits stays const either way (arrrrny/zorphy#802, #803: one
  /// pointer literal per field, and a `$`-bearing name is escaped once, in the
  /// declaration).
  String _pointerOf(
    Map<String, String> pointerConsts,
    String name,
    _DescriptorField field,
  ) {
    final constant = pointerConsts[field.name];
    return constant == null
        ? dartStringLiteral('/${field.name}')
        : '$name.$constant';
  }
}
