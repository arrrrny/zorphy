// Audit test for arrrrny/zorphy#1000 (W1 row: the mock seeder never emits a
// null key component).
//
// #843's test list recorded the composite-key mock case as "not asserted yet,
// belongs with the seeder work in #847", and #847 is closed. This test closes
// that gap: it composes a composite-key entity through the real pipeline and
// RUNS the emitted `<Name>MockData`, then asserts the seeded instance is a
// VALID composite key (every component non-null, `validateKey` ok) rather than
// merely that the emitter produced text.
//
// The source under test is the emitted program, because "seeds a null
// component" is only observable at runtime: `fromTrusted` takes non-nullable
// parameters, so a null component would surface as the emitter's documented
// `UnsupportedError` (see issue #821) or a wrong key map, never as a text
// difference in the generated source.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

/// A composite principal key with a String and an int component.
const _source = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyEntity(principalKey: [#sellerId, #sku])
abstract class $CatalogItem {
  String get sellerId;
  int get sku;
  String get title;
}
''';

/// Composes [source] through the real generator pipeline.
Future<String> _compose(String source) async {
  final root = Directory('test/.issue_1000_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  addTearDown(() {
    final directory = Directory(root);
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final fixture = Directory(root).createTempSync('fixture_');
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  try {
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    final ir = HierarchyResolver.resolveLibrary(resolved.element);
    return const ArchetypeComposer().compose(ir);
  } finally {
    await collection.dispose();
  }
}

/// Runs [composed] as a program inside `example/` (so `package:` URIs resolve)
/// and returns its combined stdout+stderr.
String _run(String composed) {
  final directory =
      (Directory('example/.dart_tool')..createSync(recursive: true))
          .createTempSync('issue_1000_program_')
          .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
  final item = CatalogItemMockData.single(seed: 3);
  final key = CatalogItem.descriptor.encodeKey(item);
  print('validateOk=\${CatalogItem.descriptor.validateKey(item).isOk}');
  print('keyFields=\${key.keys.join(',')}');
  print('noNullComponent=\${key.values.every((value) => value != null)}');
  print('sellerId=\${item.sellerId}');
  print('sku=\${item.sku}');

  final again = CatalogItemMockData.single(seed: 3);
  print(
    'stable=\${again.sellerId == item.sellerId && again.sku == item.sku}',
  );

  final many = CatalogItemMockData.list(count: 3);
  print(
    'distinctKeys=\${many.map((e) => CatalogItem.descriptor.keyDigest(e)).toSet().length}',
  );
}
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    file.path,
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

void main() {
  test('the mock seeder never emits a null composite key component', () async {
    final output = _run(await _compose(_source));

    expect(
      output,
      isNot(contains('has no seedable value')),
      reason: 'a required key component must be seedable, never omitted',
    );

    // The seeded instance is a VALID key: `validateKey` answers ok, the key
    // map carries both components in declaration order, and none is null.
    expect(output, contains('validateOk=true'));
    expect(output, contains('keyFields=sellerId,sku'));
    expect(output, contains('noNullComponent=true'));

    // The components come from the seeder's `<field>-<seed>` convention, so a
    // null/empty seed would show here. The int component is asserted as a
    // number rather than a formula: its exact seed derivation is the seeder's
    // business, but it must be a non-null numeric component.
    expect(output, contains('sellerId=sellerid-3'));
    expect(output, contains(RegExp(r'sku=\d+')));

    // `single(seed:)` is a pure function of the seed.
    expect(output, contains('stable=true'));

    // `list(count:)` seeds element `i` with `i`, and distinct seeds yield
    // distinct composite digests.
    expect(output, contains('distinctKeys=3'));
  });
}
