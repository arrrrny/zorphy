/// How a hierarchy node can be CONSTRUCTED from within the part being
/// emitted (arrrrny/zorphy#1399).
///
/// The per-part builder passes the FULL same-package graph ([fullIr]) beside
/// the locality-filtered IR it emits from. A node that is a concrete leaf in
/// the full graph is constructible on its own (`fromTrusted`). A non-leaf is
/// only constructible here when at least one of its concrete subtypes lives in
/// the part being emitted — otherwise every subtype is foreign and the part
/// cannot build it, so the emitter must NOT emit a `fromTrusted`/`fromWire`
/// call (which would not compile against an abstract base) and instead stubs
/// (a documented throw) or emits an abstract `copyWith`.
///
/// The decision reads full-graph leaf-ness from [fullIr] but walks the
/// LOCAL subtree (the node's own `directSubTypes` in the locality-filtered IR
/// the emitter is building) for the dispatch arms, because a part may only
/// reference classes it imports.
library;

import '../parser/polymorphic_ir.dart';

enum ConstructMode {
  /// A concrete leaf in the full graph: this part emits its own constructor.
  self,

  /// A non-leaf with concrete subtypes in this library: dispatch to them.
  dispatchLocal,

  /// A non-leaf whose subtypes are all foreign (other libraries): this part
  /// cannot construct it — stub `fromWire`/mock and emit an abstract
  /// `copyWith` (the base is abstract; #1399).
  foreignBase,
}

/// The concrete LEAVES strictly below [node] in the locality-filtered subtree
/// (never [node] itself, even when the filtered node happens to look like a
/// leaf — a cross-library base has no local children but is not a leaf in the
/// full graph, and counting itself would make it "dispatch" to itself, #1399).
List<ZorphyNodeIr> descendantLeaves(ZorphyNodeIr node) {
  final out = <ZorphyNodeIr>[];
  void walk(ZorphyNodeIr current) {
    for (final child in current.directSubTypes) {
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

/// The [ConstructMode] for [node] given the full graph [fullIr] and the
/// locality-filtered node (whose `directSubTypes` are the local children).
ConstructMode constructMode(
  ZorphyNodeIr node,
  PolymorphicIr? fullIr, {
  Set<String>? localQualNames,
}) {
  final full = fullIr?.nodes[node.qualifiedName];
  final fullLeaf = full?.isConcreteLeaf ?? node.isConcreteLeaf;
  if (fullLeaf) return ConstructMode.self;
  // Dispatch only on LOCAL descendant leaves, never the node itself (see
  // [descendantLeaves] — a cross-library base has no local children and must
  // stub, not recurse, when the locality filter drops its foreign children).
  final leaves = descendantLeaves(node).where(
    (leaf) =>
        localQualNames == null || localQualNames.contains(leaf.qualifiedName),
  );
  return leaves.isEmpty
      ? ConstructMode.foreignBase
      : ConstructMode.dispatchLocal;
}
