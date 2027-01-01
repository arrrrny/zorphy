part of 'json_pointer_emitter.dart';

/// Pointer resolution expression builders for [JsonPointerEmitter] —
/// the rebuild/switch closures and the subtype read/write dispatch —
/// split out of `json_pointer_emitter.dart` under the #1581 LOC
/// ceiling (issue #1581). Pure relocation: identical bodies and
/// behaviour, private extension, no public API change.
extension _JsonPointerResolution on JsonPointerEmitter {
  // ── Get / set expression builders ─────────────────────────────────

  /// The rebuild expression for a field VISIBLE on [className]: a concrete leaf
  /// writes through its own `copyWith`; a sealed node dispatches the write to
  /// the concrete leaf the receiver actually is (every leaf of a visible field
  /// carries it, so the switch is exhaustive and needs no default).
  ///
  /// [valueType] is the static type of [valueExpr] in the enclosing lens
  /// (`Object?` for the `ZorphyLens<Root, Object?>` switch, the nested target
  /// for a composed `then` lens). Every write is cast to the type the
  /// RECEIVER's `copyWith` takes for [field] — the leaf's declaration, which a
  /// covariant override may have narrowed below the root's
  /// (arrrrny/zorphy#1239).
  String _rebuild(
    String className,
    String field,
    String type,
    String valueExpr,
    String valueType, {
    bool cast = true,
  }) {
    final node = ir.rootFor(className) ?? _fields._nodeByName(className);
    if (node != null && node.isConcreteLeaf) {
      return 'root.copyWith($field: ${cast ? _writeCast(valueExpr, type, valueType) : valueExpr})';
    }
    final allLeaves = _fields._concreteLeavesBelow(className);
    if (allLeaves.isEmpty) {
      // No concrete leaf to dispatch to (a childless non-leaf should not exist,
      // but fail closed to a no-op rebuild rather than emit a broken switch).
      return 'root';
    }
    // A leaf that COMPUTES the member as a getter has no `copyWith` parameter
    // for it (issue #972), so its arm would not compile: leave it to the
    // no-op fallback.
    final localLeaves = localQualNames == null
        ? allLeaves
        : allLeaves
              .where((l) => localQualNames!.contains(l.qualifiedName))
              .toList();
    // A leaf that COMPUTES the member as a getter has no `copyWith` parameter
    // for it (issue #972), so its arm would not compile: leave it to the
    // no-op fallback.
    final leaves = [
      for (final leaf in localLeaves)
        if (!leaf.isComputedMember(field)) leaf,
    ];
    final arms = [
      for (final leaf in leaves)
        '${leaf.cleanName} _node => '
            '_node.copyWith($field: ${cast ? _writeCast(valueExpr, _fields._visibleFields(leaf)[field]?.type ?? type, valueType) : valueExpr}),',
    ];
    // A non-generic root also admits generic (type-parameterized) leaves that
    // [_concreteLeavesBelow] omits, and a computed leaf has no arm above, so
    // the switch is not exhaustive without a fallback; add the no-op arm ONLY
    // when such a case was skipped, else it would be an unreachable case on an
    // already-exhaustive switch.
    // A visible field is carried by EVERY descendant. Two different gaps share
    // "a leaf has no arm": a FOREIGN leaf (this part cannot name the receiver —
    // locality filtering) must refuse loudly, while a COMPUTED member on a
    // LOCAL leaf is a legitimate no-op (the getter computes it, copyWith has no
    // parameter, so returning the receiver unchanged preserves the value —
    // review finding #1391: do not classify computed getters as foreign
    // leaves). Only a locality gap throws; a computed-only gap no-ops.
    final uncovered = allLeaves.where((l) => !leaves.contains(l)).toList();
    final lq = localQualNames;
    final foreignGap = uncovered.any(
      (l) => lq != null && !lq.contains(l.qualifiedName),
    );
    final computedGap = uncovered.any(
      (l) => lq == null || lq.contains(l.qualifiedName),
    );
    final otherGap =
        node != null &&
        (_omitsGenericLeaf(node) ||
            _hasUnsealedDispatch(node) ||
            _hasOpenParent(node));
    final fallback = foreignGap
        ? ' _ => throw StateError("cannot rebuild a receiver this part cannot name for a visible field; refusing to return it unchanged")'
        : (otherGap || computedGap ? ' _ => root' : '');
    return 'switch (root) { ${arms.join(' ')}$fallback }';
  }

  /// [expr] cast to [target] unless it already has that static type.
  ///
  /// [valueType] is the expression's own type: an arm whose receiver declares
  /// the field unchanged needs no cast (it would be `unnecessary_cast`), while
  /// a leaf that covariant-narrowed it does (arrrrny/zorphy#1239).
  String _writeCast(String expr, String target, String valueType) =>
      target == valueType ? expr : helpers.narrowingCast(expr, target);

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

  /// Whether [node]'s subtree contains a node in another library — i.e. the
  /// class emitter emits [node] `base` (open) rather than `sealed`
  /// (cross-library open parent, #1400 review). A `switch` over an open parent
  /// needs a wildcard arm even when every concrete leaf is local, so the
  /// no-op fallback cannot be dropped on the strength of a complete leaf list.
  bool _hasOpenParent(ZorphyNodeIr node) {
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
      if (subLibrary != ownLibrary) return true;
      if (seen.add(subtype)) queue.addAll(subtype.directSubTypes);
    }
    return false;
  }

  /// Whether [node]'s subtree contains an intent dispatch node that is
  /// abstract but NOT sealed, so a `switch` over the concrete leaves below
  /// [node] is not exhaustive and needs a wildcard arm.
  ///
  /// `IntentEmitter` emits an intermediate intent as `abstract class` (only
  /// the root is `sealed`), while the sealed exhaustiveness check still counts
  /// that intermediate itself as a possible pattern. Arms for its concrete
  /// leaves therefore do not cover it (#1137).
  bool _hasUnsealedDispatch(ZorphyNodeIr node) {
    if (node.archetype == ArchetypeKind.intent &&
        !node.isConcreteLeaf &&
        !node.isSealedRoot) {
      return true;
    }
    for (final child in node.directSubTypes) {
      if (child.archetype == ArchetypeKind.intent &&
          !child.isConcreteLeaf &&
          !child.isSealedRoot) {
        return true;
      }
      if (_hasUnsealedDispatch(child)) return true;
    }
    return false;
  }

  /// The read closure for a subtype-only field: dispatch on the runtime subtype,
  /// answering `null` for a receiver that does not carry the field.
  ///
  /// When the field's cases cover EVERY concrete leaf below [className] the
  /// receiver always carries it, so the `_ => null` arm would be unreachable
  /// (`unreachable_switch_case`) and is omitted — the switch stays exhaustive.
  String _subtypeRead(String className, _Field field) {
    final arms = <String>[
      for (final entry in field.subtypes.entries)
        '${entry.key} _node => _node.${field.name},',
    ];
    final fallback =
        _coversEveryLeaf(className, field) && !_needsWildcard(className)
        ? ''
        : ' _ => null';
    return '(root) => switch (root) { ${arms.join(' ')}$fallback }';
  }

  /// The write closure for a subtype-only field: rebuild the subtype that
  /// carries it, answering the receiver unchanged for one that does not.
  ///
  /// The `_ => root` arm is dropped for the same exhaustiveness reason as
  /// [_subtypeRead].
  String _subtypeWrite(String className, _Field field) {
    final arms = <String>[
      for (final entry in field.subtypes.entries)
        '${entry.key} _node => '
            '_node.copyWith(${field.name}: ${helpers.narrowingCast('value', entry.value)}),',
    ];
    final fallback =
        _coversEveryLeaf(className, field) && !_needsWildcard(className)
        ? ''
        : ' _ => root';
    return '(root, value) => switch (root) { ${arms.join(' ')}$fallback }';
  }

  /// Whether [field]'s subtype cases name EVERY concrete leaf below
  /// [className], which makes a `switch (root)` over those cases exhaustive.
  ///
  /// Counts alone are not enough: a subset with a coincidental length match
  /// would silently drop the `_ => null` / `_ => root` fallback and emit a
  /// non-exhaustive switch, so compare against the actual leaf names.
  /// Whether a `switch (root)` over [className]'s concrete leaves still needs
  /// a wildcard arm: an unsealed abstract dispatch node below it is itself a
  /// possible pattern (#1137), and a generic leaf is omitted from the arms yet
  /// remains a possible runtime value (the same fallback [_rebuild] adds).
  bool _needsWildcard(String className) {
    final node = ir.rootFor(className) ?? _fields._nodeByName(className);
    return node == null ||
        _hasUnsealedDispatch(node) ||
        _omitsGenericLeaf(node) ||
        _hasOpenParent(node);
  }

  bool _coversEveryLeaf(String className, _Field field) {
    final leaves = _fields._concreteLeavesBelow(className);
    return leaves.isNotEmpty &&
        leaves.every((leaf) => field.subtypes.containsKey(leaf.cleanName));
  }
}
