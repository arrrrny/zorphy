// Paired test for lib/src/emission/construct_mode.dart (arrrrny/zorphy#1399).
//
// Pins the construct-mode decision the per-part emitters use to choose between
// constructing a node itself, dispatching to local subtypes, and stubbing a
// cross-library abstract base that has no local leaf. Built from hand-made IR
// (no build_runner) so the decision is pinned deterministically.

import 'package:zorphy/src/emission/construct_mode.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:test/test.dart';

ZorphyNodeIr _node(
  String qualifiedName,
  String name,
  List<ZorphyNodeIr> children, {
  bool sealedRoot = false,
}) {
  return ZorphyNodeIr(
    className: name,
    cleanName: name,
    archetype: ArchetypeKind.value,
    isSealedRoot: sealedRoot,
    isAbstractIntermediate: children.isNotEmpty,
    isConcreteLeaf: children.isEmpty,
    superTypes: const [],
    directSubTypes: children,
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: name,
    qualifiedName: qualifiedName,
  );
}

void main() {
  group('constructMode (#1399)', () {
    test('a full concrete leaf is self-constructible', () {
      final leaf = _node('pkg|lib#Circle', 'Circle', const []);
      final full = PolymorphicIr(
        nodes: {'pkg|lib#Circle': leaf},
        roots: [leaf],
        diagnostics: const [],
      );
      expect(constructMode(leaf, full), ConstructMode.self);
    });

    test('a non-leaf with a local leaf child dispatches to them', () {
      final leaf = _node('pkg|lib#Circle', 'Circle', const []);
      final root = _node('pkg|lib#Shape', 'Shape', [leaf]);
      final full = PolymorphicIr(
        nodes: {'pkg|lib#Shape': root, 'pkg|lib#Circle': leaf},
        roots: [root],
        diagnostics: const [],
      );
      // The same full node as the filtered node (single-library hierarchy).
      expect(constructMode(root, full), ConstructMode.dispatchLocal);
    });

    test('a cross-library base with all-foreign children stubs, never '
        'self-recurses', () {
      // The full graph knows Shape -> Circle, but the PART being emitted sees
      // Shape with no local children (the closure pruned Circle to another
      // library). It must be a foreign base, not a self-dispatch leaf.
      final leaf = _node('pkg|lib#Circle', 'Circle', const []);
      final fullShape = _node('pkg|lib#Shape', 'Shape', [leaf]);
      final full = PolymorphicIr(
        nodes: {'pkg|lib#Shape': fullShape, 'pkg|lib#Circle': leaf},
        roots: [fullShape],
        diagnostics: const [],
      );
      // The filtered node: same qualifiedName, but no local children.
      final closureShape = _node('pkg|lib#Shape', 'Shape', const []);
      expect(constructMode(closureShape, full), ConstructMode.foreignBase);
    });

    test('a cross-library base does NOT dispatch to itself (no recursion)', () {
      final leaf = _node('pkg|lib#Circle', 'Circle', const []);
      final fullShape = _node('pkg|lib#Shape', 'Shape', [leaf]);
      final full = PolymorphicIr(
        nodes: {'pkg|lib#Shape': fullShape, 'pkg|lib#Circle': leaf},
        roots: [fullShape],
        diagnostics: const [],
      );
      final closureShape = _node('pkg|lib#Shape', 'Shape', const []);
      // Regression: the old code treated the closure leaf as a rotation arm
      // and emitted `ShapeMockData.single -> ShapeMockData.single`.
      final mode = constructMode(closureShape, full);
      expect(mode, isNot(ConstructMode.dispatchLocal));
      expect(mode, ConstructMode.foreignBase);
    });

    test(
      'descendantLeaves returns only the concrete leaves below the node',
      () {
        final leafA = _node('pkg|lib#A', 'A', const []);
        final leafB = _node('pkg|lib#B', 'B', const []);
        final mid = _node('pkg|lib#Mid', 'Mid', [leafA, leafB]);
        final root = _node('pkg|lib#Root', 'Root', [mid]);
        // Depth-first: the two leaves, not the intermediate Mid. A mutant that
        // adds a non-leaf or mis-walks changes this list.
        expect(descendantLeaves(root), [leafA, leafB]);
      },
    );

    test('constructMode filters descendants by localQualNames (foreignBase when all foreign)', () {
      final leafA = _node('pkg|lib#A', 'A', const []);
      final leafB = _node('pkg|lib#B', 'B', const []);
      final root = _node('pkg|lib#Root', 'Root', [leafA, leafB]);
      final full = PolymorphicIr(
        nodes: {'pkg|lib#Root': root, 'pkg|lib#A': leafA, 'pkg|lib#B': leafB},
        roots: [root],
        diagnostics: const [],
      );
      // Both descendants are foreign to this part -> stub, not dispatchLocal.
      // Ignoring the localQualNames filter would say dispatchLocal here.
      expect(
        constructMode(root, full, localQualNames: {'pkg|lib|Other'}),
        ConstructMode.foreignBase,
      );
      // One local leaf remains -> dispatchLocal (filter applied, not ignored).
      expect(
        constructMode(root, full, localQualNames: {'pkg|lib#A'}),
        ConstructMode.dispatchLocal,
      );
    });
  });
}
