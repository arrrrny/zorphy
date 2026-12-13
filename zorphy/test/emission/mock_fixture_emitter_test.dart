// Paired test for lib/src/emission/mock_fixture_emitter.dart: the mock seeder
// is the only place a field's seed expression is decided, so a depth lost on
// one collection branch or an example read as raw analyzer objects never
// reaches a compiler check anywhere else.
//
// Two defects are pinned here (zorphy#1076):
//
//   * the `Set<T>` branch of the structured seed dropped the
//     `depthExpression` its `List` and `Map` siblings forward. In
//     `samplePatch()` (literal depth `1`, no `depth` parameter) a nested
//     contract element then emitted `depth: depth + 1` into a method that
//     declares no `depth` — the generated library did not compile;
//   * a collection `@ZorphyMock(example: …)` arrived with analyzer objects as
//     its elements, so the kind check rejected it and the type-derived seed
//     silently won. The example must seed the field.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<String> _compose(String source) async {
  final root = Directory('test/.mock_fixture_emitter_tmp').absolute.path;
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
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

/// The body of the declaration starting at [signature], up to its closing
/// brace at method indentation.
String _bodyOf(String source, String signature) {
  final start = source.indexOf(signature);
  expect(
    start,
    isNonNegative,
    reason: 'no `$signature` in the composed source',
  );
  final end = source.indexOf('\n  }', start);
  expect(end, isNonNegative, reason: 'unterminated `$signature`');
  return source.substring(start, end);
}

/// Runs [composed] with [body] as `main` inside `example/` and returns its
/// combined stdout+stderr.
String _run(String composed, String body) {
  final directory = Directory('example/.dart_tool')
      .createTempSync('mock_fixture_emitter_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
$body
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

const _setSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class $LocalValue {
  factory $LocalValue.text(String name) = $LocalValueText;
}

class $LocalValueText implements $LocalValue {
  final String name;
  const $LocalValueText(this.name);
}

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;

  // The CONCRETE union root, not the `$` contract: the field names a class
  // this run emits, so the Set fallback is the only place its depth is decided.
  Set<List<LocalValue>> get values;
}
''';

const _hintSource = r'''
@ZorphyValue()
abstract class $HintDoc {
  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  @ZorphyMock(example: {7, 8})
  Set<int> get tags;

  @ZorphyMock(example: {'a': 10})
  Map<String, int> get prices;

  @ZorphyMock(example: 'plain')
  String get label;
}
''';

void main() {
  group('Set fallback forwards depthExpression (zorphy#1076)', () {
    late String out;

    setUpAll(() async {
      out = await _compose('$_annotationImport$_setSource');
    });

    test('samplePatch uses the literal depth for a nested Set element', () {
      final samplePatch = _bodyOf(out, 'ProbeDocPatch samplePatch() {');
      expect(samplePatch, contains('depth: 1'));
      expect(
        samplePatch,
        isNot(contains('depth + 1')),
        reason: 'samplePatch declares no `depth` parameter',
      );
    });

    test('single() keeps the incremented depth', () {
      final single = _bodyOf(out, 'ProbeDoc single({');
      expect(single, contains('depth: depth + 1'));
    });

    test('the composed library compiles and runs', () {
      final output = _run(out, """
  final doc = ProbeDocMockData.single(seed: 1);
  print('values=\${doc.values}');
  print('patch=\${ProbeDocMockData.samplePatch()}');
""");
      expect(output, contains('patch='));
    });
  });

  group('collection examples seed their field (zorphy#1076)', () {
    test('the composed program prints every example', () async {
      final out = await _compose('$_annotationImport$_hintSource');
      final output = _run(out, """
  final hints = HintDocMockData.single(seed: 1);
  print('numbers=\${hints.numbers}');
  print('tags=\${hints.tags}');
  print('prices=\${hints.prices}');
  print('label=\${hints.label}');
""");
      expect(output, contains('numbers=[7, 8]'));
      expect(output, contains('tags={7, 8}'));
      expect(output, contains('prices={a: 10}'));
      expect(output, contains('label=plain'));
    });
  });
}
