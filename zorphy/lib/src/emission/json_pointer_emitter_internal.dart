part of 'json_pointer_emitter.dart';

class _JsonPointerFields {
  final JsonPointerEmitter _self;

  /// Per-emitter-instance memo of `_visibleFields` (#1595): one computation per
  /// node per emission pass instead of one per call site. The IR is immutable
  /// for the emitter's lifetime, so a node's visible map never changes.
  final Map<ZorphyNodeIr, Map<String, _Field>> _visibleCache = {};

  _JsonPointerFields(this._self);

  /// The node's whole visible payload — own fields first, then each ancestor's,
  /// the first declaration of a name winning. Memoized per emitter instance.
  Map<String, _Field> _visibleFields(ZorphyNodeIr node) =>
      _visibleCache.putIfAbsent(node, () => _computeVisibleFields(node));

  Map<String, _Field> _computeVisibleFields(ZorphyNodeIr node) {
    final result = <String, _Field>{};
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        result.putIfAbsent(
          field.name,
          () => _Field(
            name: field.name,
            wireName: field.wireName,
            type: concreteTypeName(
              field.emitsQuestionMark ? '${field.type}?' : field.type,
            ),
          ),
        );
      }
    }
    return result;
  }

  /// Fields carried by a STRICT subtype but not visible on this node, keyed by
  /// segment name. Each entry records the concrete leaf clean name -> the field
  /// type AS DECLARED there (a covariant narrowing keeps the leaf's type).
  Map<String, _Field> _subtypeOnlyFields(ZorphyNodeIr node) {
    final visible = _visibleFields(node).keys.toSet();
    final result = <String, _Field>{};
    // Issue #1383: restrict the subtype map to the leaves this library
    // declares, so the generated subtype switches don't name a cross-library
    // leaf (its part does not declare it); the fallback arm covers it.
    final allLeaves = _concreteLeavesBelow(node.cleanName);
    final leaves = _self.localQualNames == null
        ? allLeaves
        : allLeaves
              .where((l) => _self.localQualNames!.contains(l.qualifiedName))
              .toList();
    for (final leaf in leaves) {
      for (final field in _visibleFields(leaf).entries) {
        if (visible.contains(field.key)) continue;
        final type = field.value.type;
        // A static member cannot name a type parameter, so a field a generic
        // leaf types with its own `T` is not advertised — the segment still
        // resolves through any non-generic declarer (handled by the generic
        // leaf being pruned from the composed library anyway).
        result.putIfAbsent(
          field.key,
          () => _Field(
            name: field.key,
            wireName: field.value.wireName,
            type: type,
          ),
        );
        result[field.key]!.subtypes[leaf.cleanName] = type;
      }
    }
    return result;
  }

  /// The concrete leaves strictly below [className], depth-first.
  List<ZorphyNodeIr> _concreteLeavesBelow(String className) {
    final node = _self.ir.rootFor(className) ?? _nodeByName(className);
    if (node == null) return const [];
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

  /// The clean name of the composed class a field's type names, when that type
  /// is another node that will carry a `resolvePath` — the nested-delegation
  /// target. `null` for a scalar, a collection, a generic or an unknown type.
  String? _nestedTarget(String type) {
    var base = type;
    if (base.endsWith('?')) base = base.substring(0, base.length - 1);
    // Only a BARE class reference is a nested target: a `List<T>` / `Map<K, V>`
    // is a collection the pointer does not descend into.
    if (base.contains('<') || base.contains(',')) return null;
    base = concreteTypeName(base);
    return _self._resolverNames.contains(base) ? base : null;
  }

  /// First node in [_self.ir] whose `cleanName` matches, or `null`.
  ///
  /// This assumes a single-library graph where `cleanName` is unique. A
  /// multi-library `PolymorphicIr` with two libraries sharing a name would
  /// silently pick the first — the same first-match caveat `nodeFor`/`rootFor`
  /// document.
  ZorphyNodeIr? _nodeByName(String cleanName) {
    for (final node in _self.ir.nodes.values) {
      if (node.cleanName == cleanName) return node;
    }
    return null;
  }
}

/// One pointer segment: its name, its declared type on the emitting node, and —
/// for a subtype-only field — the concrete leaf clean name -> declared type.
final class _Field {
  final String name;
  final String type;

  /// The declared wire key (`@ZorphyField(wireName: …)`), or [name]
  /// (zorphy#1025).
  final String wireName;
  final Map<String, String> subtypes = {};

  _Field({required this.name, required this.type, String? wireName})
    : wireName = wireName ?? name;
}
