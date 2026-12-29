// Paired test for lib/src/parser/hierarchy_resolver/resolver_graph_checks.dart:
// the interface-shape predicates the node readers consume.
//
// Both helpers are private and reachable only through the resolver's public
// entry point, so each case resolves a real fixture and asserts the IR:
// `_hasMembers` decides whether a generic intent interface is dropped with
// ZORPHY_E006, and `_declaringField` is what lets a `@ZorphyDomainBool()` on a
// real field survive the implicit getter that shadows it.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// Resolves [source] through the real analyzer session and returns the IR.
Future<PolymorphicIr> _resolveIr(String source) async {
  final root = Directory('test/.resolver_graph_checks_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// The node declared as [className], failing loudly when the resolver produced
/// none — a silent `null` would turn every assertion below into a no-op.
ZorphyNodeIr _node(PolymorphicIr ir, String className) {
  final node = ir.nodeFor(className);
  if (node == null) {
    throw StateError(
      'no IR node for $className in '
      '${ir.nodes.values.map((n) => n.className).toList()}',
    );
  }
  return node;
}

void main() {
  const header = """
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';
""";

  group('generic interface with an instance member (E006 member-drop removed)', () {
    test('a generic interface with an INSTANCE member is kept', () async {
      final ir = await _resolveIr(
        '$header'
        '''
abstract class Holder<T> {
  T get value;
}

@ZorphyIntent()
abstract class \$BoxIntent<T> implements Holder<T> {
  String get id;
}
''',
      );

      // #1452 removed the stale E006 member-drop: the generated intent declares
      // its own type parameters, so `Holder<T>` is satisfiable and kept.
      expect(_node(ir, r'$BoxIntent').declaredInterfaces, ['Holder<T>']);
      expect(
        ir.diagnostics.map((d) => d.code),
        isNot(contains(ZorphyDiagnosticCode.e006InterfaceTypeParameter)),
      );
    });

    test('a generic interface with only STATIC members is a marker', () async {
      final ir = await _resolveIr(
        '$header'
        '''
abstract class StaticOnly<T> {
  static int count = 0;
  static int get size => 0;
  static set size(int value) {}
  static void reset() {}
}

@ZorphyIntent()
abstract class \$BoxIntent<T> implements StaticOnly<T> {
  String get id;
}
''',
      );

      expect(_node(ir, r'$BoxIntent').declaredInterfaces, ['StaticOnly<T>']);
      expect(
        ir.diagnostics.map((d) => d.code),
        isNot(contains(ZorphyDiagnosticCode.e006InterfaceTypeParameter)),
        reason:
            'static-only members are not instance members, so the '
            'generated intent is still provably a StaticOnly<T>',
      );
    });
  });

  group('_declaringField', () {
    test('reads the annotation from a real field behind its getter', () async {
      final ir = await _resolveIr(
        '$header'
        '''
@ZorphyValue()
abstract class \$Doc {
  @ZorphyDomainBool()
  final bool archived;
  // Body-less getter: a body-carrying getter is COMPUTED now (#1452), so this
  // unannotated payload member is a genuine field and must not be domain-bool.
  bool get paid;
}
''',
      );

      final node = _node(ir, r'$Doc');
      expect(
        node.fields
            .firstWhere((field) => field.name == 'archived')
            .isDomainBool,
        isTrue,
        reason: 'the implicit getter carries no annotation; the field does',
      );
      expect(
        node.fields.firstWhere((field) => field.name == 'paid').isDomainBool,
        isFalse,
      );
    });
  });
}
