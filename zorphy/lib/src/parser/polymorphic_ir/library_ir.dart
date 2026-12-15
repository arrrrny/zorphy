part of '../polymorphic_ir.dart';

final class PolymorphicIr {
  /// Every node in the graph, keyed by qualified name
  /// (`libraryUri#ClassName`) so two libraries may declare same-named
  /// classes without one silently winning. A caller that knows the class
  /// name can still reach a node through [nodeFor].
  final Map<String, ZorphyNodeIr> nodes;

  /// The hierarchy roots, in declaration order.
  final List<ZorphyNodeIr> roots;

  /// Every diagnostic found while resolving, in discovery order.
  final List<ZorphyDiagnostic> diagnostics;

  const PolymorphicIr({
    required this.nodes,
    required this.roots,
    required this.diagnostics,
  });

  /// An empty graph — a library with no archetype annotations.
  static const PolymorphicIr empty = PolymorphicIr(
    nodes: {},
    roots: [],
    diagnostics: [],
  );

  /// Whether any diagnostic would block generation.
  bool get hasErrors => diagnostics.any((d) => d.isError);

  /// The ROOT node whose clean name is [cleanName], or `null`.
  ///
  /// Matching on the clean name is what the issue's fixtures describe
  /// (`rootFor('UiNode')`), and it is unambiguous inside one hierarchy.
  ZorphyNodeIr? rootFor(String cleanName) {
    for (final root in roots) {
      if (root.cleanName == cleanName) return root;
    }
    return null;
  }

  /// The node declared as [className] (prefixes included), or `null`.
  ///
  /// The map is keyed by qualified name, so a bare class name is resolved by
  /// a scan — unique in a single-library graph, and the first match in a
  /// multi-library one. Callers that need a specific library's node should
  /// key by `libraryUri#ClassName` directly.
  ZorphyNodeIr? nodeFor(String className) {
    final direct = nodes[className];
    if (direct != null) return direct;
    for (final node in nodes.values) {
      if (node.className == className) return node;
    }
    return null;
  }
}
