// Paired test for lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart:
// the intent payload encodability verdict and the type predicates behind it.
//
// The diagnostic-location lookup (`_nameLocation`) this file used to pin moved
// to resolve_phases.dart in the #1026 module split, so its assertion moved to
// resolve_phases_test.dart with it. zorphy#1114 narrowed this file's `on Object`
// catch around the analyzer session read to the expected `AnalysisException`,
// so an analyzer-API break propagates instead of being masked.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.issue_1114_helpers_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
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

void main() {
  test('an intent payload keeps only canonical command forms', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class \$TickIntent {
  String get id;
  DateTime get at;
  Duration get every;
}
''');

    final message = ir.diagnostics
        .firstWhere(
          (diagnostic) =>
              diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
        )
        .message;
    expect(message, contains('"every"'));
    expect(message, isNot(contains('"at"')));
  });

  // The interface rule [_singleWireInterface] owns: an explicit interface
  // contract is preferred over the type's own codec, and two candidates are
  // ambiguous, so neither is recorded (arrrrny/zorphy#1238, #1257).
  test('a wire type with two candidate interfaces records no codec', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class First {
  static ZorphyBoundaryResult<First> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

abstract interface class Second {
  static ZorphyBoundaryResult<Second> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

class Both implements First, Second {
  static ZorphyBoundaryResult<Both> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class Probe {
  Both get both;
}
''');

    final both = ir
        .nodeFor('Probe')!
        .fields
        .singleWhere((field) => field.name == 'both');
    expect(both.wireInterfaceCodecs, isEmpty);
  });
}
