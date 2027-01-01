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
    // The standalone decision is based on ALL non-generic concrete leaves,
    // before locality filtering (#1400 review): a root with no emittable leaf
    // at all uses the root patch, but a root whose leaves are all foreign
    // must NOT fall through to it — this part cannot name those leaves, so the
    // diff keeps the unsupported ArgumentError instead of dropping leaf-only
    // changes.
    final allLeafNodes = [
      for (final leaf in node.allConcreteLeaves)
        if (leaf.typeParameters.isEmpty) leaf,
    ];
    if (allLeafNodes.isEmpty) {
      // Standalone entity (or a root with no emittable leaf patch): the
      // root's own patch is the only surface, and it diffs every field.
      return Code('return ${name}Patch.diff(previous, next);');
    }
    final leaves = localQualNames == null
        ? allLeafNodes
        : allLeafNodes
              .where((l) => localQualNames!.contains(l.qualifiedName))
              .toList();
    if (leaves.isEmpty) {
      // Every concrete leaf is foreign: this part cannot name any of them.
      return Code(
        "throw ArgumentError.value(next, 'next', '$name.descriptor.diff cannot "
        'represent a change from \${previous.runtimeType} to '
        "\${next.runtimeType}: a patch cannot change the runtime subtype.');",
      );
    }
    final lines = <String>[
      for (final leaf in leaves)
        'if (previous is ${leaf.cleanName} && next is ${leaf.cleanName}) { '
            'return ${leaf.cleanName}Patch.diff(previous, next); }',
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
    Set<String>? localQualNames,
  }) {
    final valueExpr = cast ? helpers.narrowingCast(value, type) : value;
    if (node.isConcreteLeaf) {
      return 'entity.copyWith($field: $valueExpr)';
    }
    final allLeaves = _concreteLeavesBelow(node);
    final localLeaves = (localQualNames == null)
        ? allLeaves
        : allLeaves
              .where((l) => localQualNames.contains(l.qualifiedName))
              .toList();
    // A leaf that COMPUTES the member as a getter has no `copyWith` parameter
    // for it (issue #972), so its arm would not compile: exclude it from the
    // arms and let the no-op fallback cover it (review finding #1391 — a
    // computed getter is not a foreign leaf).
    final leaves = [
      for (final leaf in localLeaves)
        if (!leaf.isComputedMember(field)) leaf,
    ];
    final uncovered = allLeaves.where((l) => !leaves.contains(l)).toList();
    final lq = localQualNames;
    // A non-generic root also admits generic (type-parameterized) leaves that
    // [_concreteLeavesBelow] omits, so the switch is not exhaustive without a
    // fallback; add the no-op arm ONLY when such a subtree was skipped, else it
    // would be an unreachable case on an already-exhaustive switch. A parent
    // emitted `base` (a cross-library subtype exists, #1383) is open, so a
    // switch over it needs the fallback even when every local leaf is listed.
    // A visible field is carried by every descendant, so a foreign leaf this
    // part cannot name must not silently fall back to the unchanged entity —
    // that drops the write. Refuse loudly instead. Open-parent/generic-only
    // gaps (no foreign leaf) keep the no-op fallback; a COMPUTED member on a
    // local leaf is a legitimate no-op (the getter computes it, copyWith has
    // no parameter), not a foreign leaf.
    final foreignGap =
        lq != null && uncovered.any((l) => !lq.contains(l.qualifiedName));
    final computedGap = uncovered.any(
      (l) => lq == null || lq.contains(l.qualifiedName),
    );
    final otherGap = !_emitsSealed(node) || _omitsGenericLeaf(node);
    if (leaves.isEmpty) {
      // No local arms to write through: refuse when a foreign leaf is
      // uncovered (the silent 'entity' would drop the write); otherwise the
      // no-op below is correct (#972 computed members / open parent).
      return foreignGap
          ? 'switch (entity) { _ => throw StateError("cannot rebuild a receiver this part cannot name for a visible field; refusing to return it unchanged") }'
          : 'entity';
    }
    final arms = [
      for (final leaf in leaves)
        '${leaf.cleanName} _node => '
            '_node.copyWith($field: $valueExpr),',
    ];
    final fallback = foreignGap
        ? ' _ => throw StateError("cannot rebuild a receiver this part cannot name for a visible field; refusing to return it unchanged")'
        : (otherGap || computedGap ? ' _ => entity' : '');
    return 'switch (entity) { ${arms.join(' ')}$fallback }';
  }

  /// Whether [node] is emitted `sealed` — i.e. it has no subtype declared
  /// outside its own library (#1383). The class emitter seals a hierarchy node
  /// only when the whole subtree stays in one library; a node with a
  /// cross-library descendant is emitted `base` (open), and a switch over an
  /// open type needs a fallback arm to be exhaustive.
  bool _emitsSealed(ZorphyNodeIr node) {
    final sep = node.qualifiedName.indexOf('#');
    final ownLibrary = sep < 0
        ? node.qualifiedName
        : node.qualifiedName.substring(0, sep);
    final seen = <ZorphyNodeIr>{node};
    final queue = <ZorphyNodeIr>[...node.directSubTypes];
    while (queue.isNotEmpty) {
      final subtype = queue.removeLast();
      final ssep = subtype.qualifiedName.indexOf('#');
      final subLibrary = ssep < 0
          ? subtype.qualifiedName
          : subtype.qualifiedName.substring(0, ssep);
      if (subLibrary != ownLibrary) return false;
      if (seen.add(subtype)) queue.addAll(subtype.directSubTypes);
    }
    return true;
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
