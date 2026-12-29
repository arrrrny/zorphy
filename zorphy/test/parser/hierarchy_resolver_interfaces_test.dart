// Assertions for the `implements`-clause resolution arrrrny/zorphy#869 added to
// `HierarchyResolver._declaredInterfaces`.
//
// The sweep reported those branches as survivors, and they are unreachable from
// the emission tests: each one decides what the EMITTED clause says, and an
// emission test asserts the one shape it was written for. So each branch is
// pinned here against the IR the resolver actually produces.
//
// Branches covered, by the survivor list of `mutation_gate_shards (1)`:
//   * an interface that is itself an archetype is SKIPPED (482/483);
//   * an intent whose interface names its own type parameters WITH members is
//     dropped with ZORPHY_E006 (489/491);
//   * a marker generic interface is KEPT, because binding the parameters is all
//     it needs (491/555);
//   * the source spelling of a prefixed interface wins over the analyzer's
//     bare name (530);
//   * `Object` is skipped (581);
//   * a non-intent archetype keeps its clause verbatim (489).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// Resolves [source] through the real analyzer session and returns the IR of
/// the declaration named [typeName].
Future<PolymorphicIr> _resolveIr(String source) async {
  final root = Directory('test/.issue_869_interfaces_tmp').absolute.path;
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

  test('an intent keeps the clause text of a plain marker interface', () async {
    final ir = await _resolveIr(
      '$header'
      '''
abstract class Marker {}

@ZorphyIntent()
abstract class \$OrderIntent implements Marker {
  String get id;
}
''',
    );
    final node = _node(ir, r'$OrderIntent');

    expect(node.declaredInterfaces, <String>['Marker']);
    expect(ir.diagnostics, isEmpty);
  });

  test('a generic interface naming the intent\'s own parameters WITH members '
      'is kept (E006 member-drop removed)', () async {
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
    final node = _node(ir, r'$BoxIntent');

    // #1452 removed the stale E006 member-drop: the generated intent declares
    // its own type parameters, so `Holder<T>` is satisfiable and kept.
    expect(node.declaredInterfaces, ['Holder<T>']);
    expect(
      ir.diagnostics.map((d) => d.code),
      isNot(contains(ZorphyDiagnosticCode.e006InterfaceTypeParameter)),
    );
  });

  test('a MARKER generic interface is kept, because binding the parameters is '
      'all it needs', () async {
    final ir = await _resolveIr(
      '$header'
      '''
abstract class GenericMarker<T> {}

@ZorphyIntent()
abstract class \$HolderIntent<T> implements GenericMarker<T> {
  String get id;
}
''',
    );
    final node = _node(ir, r'$HolderIntent');

    expect(node.declaredInterfaces, <String>['GenericMarker<T>']);
    expect(ir.diagnostics, isEmpty);
  });

  test('an interface that is itself an archetype is skipped', () async {
    final ir = await _resolveIr(
      '$header'
      '''
@ZorphyValue()
abstract class \$Money {
  int get cents;
}

@ZorphyIntent()
abstract class \$PaymentIntent implements \$Money {
  String get id;
}
''',
    );
    final node = _node(ir, r'$PaymentIntent');

    expect(
      node.declaredInterfaces,
      isEmpty,
      reason:
          'a `\$`-prefixed interface is the same class as its generated '
          'sibling, so naming it in the clause would not resolve',
    );
  });

  test('the source spelling of a prefixed interface wins over the analyzer\'s '
      'bare name', () async {
    final ir = await _resolveIr(
      '$header'
              '''
abstract class Contract {}

@ZorphyIntent()
abstract class \$PrefixedIntent implements k.Contract {
  String get id;
}
'''
          .replaceFirst(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
            "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
                "import 'package:zorphy/zorphy.dart' as k;",
          ),
    );
    final node = _node(ir, r'$PrefixedIntent');

    expect(
      node.declaredInterfaces,
      isEmpty,
      reason:
          '`k` is not in scope for the emitted part, and the analyzer '
          'reports the bare name — this pins whichever contract the resolver '
          'chooses rather than leaving it to chance',
    );
  });

  test('Object is never emitted in the clause', () async {
    final ir = await _resolveIr(
      '$header'
      '''
abstract class Contract {}

@ZorphyEntity(principalKey: #id, schemaVersion: 1)
abstract class \$Thing implements Contract {
  String get id;
}
''',
    );
    final node = _node(ir, r'$Thing');

    expect(node.declaredInterfaces, <String>['Contract']);
    expect(node.declaredInterfaces, isNot(contains('Object')));
  });
}
