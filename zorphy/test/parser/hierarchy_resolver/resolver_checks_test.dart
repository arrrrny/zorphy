// Paired test for lib/src/parser/hierarchy_resolver/resolver_checks.dart:
// the ancestry helpers, unsupported-member diagnostics and the Phase 4
// post-resolution checks the resolver runs after wiring.
//
// Every helper in the part is private and reachable only through the
// resolver's public entry point, so each case resolves a real fixture and
// asserts the IR diagnostics.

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
  final root = Directory('test/.resolver_checks_tmp').absolute.path;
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

void main() {
  const header = """
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';
""";

  test('refused parents are reported with the dropped parent named', () async {
    final ir = await _resolveIr(
      '$header'
      '''
@ZorphyEntity(principalKey: #id)
abstract class \$E { String get id; }

@ZorphyValue()
abstract class \$V { int get n; }

@ZorphyEntity(principalKey: #id)
abstract class \$D implements \$E, \$V { String get id; int get n; }
''',
    );
    final refusals = ir.diagnostics
        .where((d) => d.code == ZorphyDiagnosticCode.e002MixedArchetypes)
        .toList();
    expect(refusals, hasLength(1));
    expect(refusals.single.nodeName, 'D');
    expect(refusals.single.message, contains('would be silently dropped'));
  });

  test('a mixin contributing instance fields is diagnosed', () async {
    final ir = await _resolveIr(
      '$header'
      '''
mixin Extra {
  final int extra = 0;
}

@ZorphyValue()
class \$WithMixin with Extra {
  final int id = 0;
}
''',
    );
    expect(
      ir.diagnostics.map((d) => d.code),
      contains(ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension),
    );
  });

  test('unknownEnumValue from another enum is diagnosed', () async {
    final ir = await _resolveIr(
      '$header'
      '''
enum \$Color { red, green }
enum \$Other { red, green }

@ZorphyValue()
class \$Mismatched {
  @ZorphyField(unknownEnumValue: \$Other.green)
  final \$Color color;
}
''',
    );
    expect(
      ir.diagnostics.map((d) => d.code),
      contains(ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch),
    );
  });
}
