/// Diff/rebuild helpers and leaf discovery.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

extension _EntityDescriptorDiff on EntityDescriptorGenerator {
  /// The body of the generated `diff`.
  ///
  /// A STANDALONE entity's `<Entity>Patch.diff` compares every field, so the
  /// plain delegation already satisfies the contract. A HIERARCHY ROOT's
  /// `<Root>Patch.diff` compares only the root's SHARED fields (its shared
  /// patch applies to any subtype while leaving leaf-only fields intact), so
  /// applying it to `previous` silently drops a leaf-only change or a runtime
  /// subtype replacement — `applyPatch(previous, diff(previous, next))` can
  /// then differ from `next` without any error.
  ///
  /// The composer emits a concrete `<Leaf>Patch` for every concrete leaf, each
  /// extending `<Root>Patch` (hence a `ZorphyPatch<Root>`), whose `diff` covers
  /// the leaf's WHOLE payload including leaf-only fields. Dispatch on the
  /// runtime subtype when both values are the same leaf — that patch reproduces
  /// `next` exactly. A patch rebuilds its target through that target's
  /// `copyWith`, so it can never change the runtime subtype: when the two
  /// values are different leaves (or an unhandled instance), FAIL with an
  /// [ArgumentError] rather than return a patch that silently loses the change.
  Code _diffBody(ZorphyNodeIr node) {
    final name = node.cleanName;
    final leaves = [
      for (final leaf in node.allConcreteLeaves)
        if (leaf.typeParameters.isEmpty) leaf.cleanName,
    ];
    if (leaves.isEmpty) {
      // Standalone entity (or a root with no emittable leaf patch): the
      // root's own patch is the only surface, and it diffs every field.
      return Code('return ${name}Patch.diff(previous, next);');
    }
    final lines = <String>[
      for (final leaf in leaves)
        'if (previous is $leaf && next is $leaf) { '
            'return ${leaf}Patch.diff(previous, next); }',
      "throw ArgumentError.value(next, 'next', '$name.descriptor.diff cannot "
          'represent a change from \${previous.runtimeType} to '
          "\${next.runtimeType}: a patch cannot change the runtime subtype.');",
    ];
    return Code(lines.join('\n'));
  }

  /// The rebuild expression for a write through a descriptor field. A concrete
  /// leaf writes through its own `copyWith`; a sealed hierarchy ROOT has no
  /// `copyWith` of its own, so the write dispatches on the runtime subtype the
  /// same way [JsonPointerEmitter] does — every concrete leaf below the root
  /// carries the root's visible fields.
  String _rebuild(
    ZorphyNodeIr node,
    String field,
    String type, {
    String value = 'value',
    bool cast = true,
  }) {
    final valueExpr = cast ? helpers.narrowingCast(value, type) : value;
    if (node.isConcreteLeaf) {
      return 'entity.copyWith($field: $valueExpr)';
    }
    final leaves = _concreteLeavesBelow(node);
    if (leaves.isEmpty) return 'entity';
    final arms = [
      for (final leaf in leaves)
        '${leaf.cleanName} _node => '
            '_node.copyWith($field: $valueExpr),',
    ];
    // A non-generic root also admits generic (type-parameterized) leaves that
    // [_concreteLeavesBelow] omits, so the switch is not exhaustive without a
    // fallback; add the no-op arm ONLY when such a subtree was skipped, else it
    // would be an unreachable case on an already-exhaustive switch.
    final fallback = _omitsGenericLeaf(node) ? ' _ => entity' : '';
    return 'switch (entity) { ${arms.join(' ')}$fallback }';
  }

  /// Whether [node]'s subtree contains a generic (type-parameterized) child that
  /// [_concreteLeavesBelow] skips — such a leaf is still a possible runtime
  /// value of a non-generic root, so the rebuild switch needs a fallback arm to
  /// stay exhaustive.
  bool _omitsGenericLeaf(ZorphyNodeIr node) {
    for (final child in node.directSubTypes) {
      if (child.typeParameters.isNotEmpty) return true;
      if (_omitsGenericLeaf(child)) return true;
    }
    return false;
  }

  /// The concrete leaves strictly below [node], depth-first.
  List<ZorphyNodeIr> _concreteLeavesBelow(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      for (final child in current.directSubTypes) {
        if (child.typeParameters.isNotEmpty) continue;
        if (child.isConcreteLeaf) {
          out.add(child);
        } else {
          walk(child);
        }
      }
    }

    walk(node);
    return out;
  }
}
