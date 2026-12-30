// Regression for arrrrny/zorphy#1518: a raw-less `literalString` on a user
// wireName/field name emits live $-interpolation into the generated contract
// test, so the generated test does not compile (`undefined_identifier`). The
// fix escapes the null-row key (`_string`) and the sample values (`raw: true`).
//
// This test emits a contract test for an entity with a
// `@ZorphyField(wireName: r'$type')` nullable string (its null-row key) and a
// `price$cents` string field (its sample values), extracts those emitted
// literals, and proves they compile clean under `dart analyze --fatal-infos`
// with their intended values. On the unfixed tree the emitted literals are
// bare interpolations and the probe analysis fails.
import 'dart:io';

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/sample_value_ast_builder.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

ZorphyContractFieldSpec _stringField(
  String name,
  String wireKey, {
  bool nullable = false,
}) => ZorphyContractFieldSpec(
  name: name,
  wireKey: wireKey,
  dartTypeSource: nullable ? 'String?' : 'String',
  typeKind: ContractFieldTypeKind.string,
  isNullable: nullable,
);

/// The issue's reproduction entity: a nullable string whose wire name is
/// `$type` (null-row key) and a string field named `price$cents` (sample
/// value). Both carry a literal `$` that must not interpolate.
ZorphyContractSpec _escapingSpec() => ZorphyContractSpec(
  sourceLibraryUri: 'package:sample/escaping.dart',
  archetypeName: 'Escaping',
  kind: ZorphyArchetypeKind.value,
  variants: [
    ZorphyContractVariantSpec(
      concreteClassName: 'Escaping',
      fields: [
        _stringField('type', r'$type', nullable: true),
        _stringField(r'price$cents', r'price$cents'),
      ],
      pointerPaths: <String>['/type', r'/price$cents'],
    ),
  ],
);

/// Renders an expression to source the way the contract emitter does.
String _source(Expression expression) => expression
    .accept(
      DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
    )
    .toString();

/// Writes [source] into a throwaway probe package and analyzes it under
/// `--fatal-infos`; returns the exit code and combined output.
({int exitCode, String output}) _analyzeProbe(String source) {
  // Unique, issue-numbered scratch dir — never a predictable shared path (#854).
  final dir = Directory.systemTemp.createTempSync('probe_1518_');
  addTearDown(() => dir.deleteSync(recursive: true));
  File('${dir.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_1518\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n',
  );
  Directory('${dir.path}/lib').createSync();
  File('${dir.path}/lib/probe.dart').writeAsStringSync(source);
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: dir.path);
  if (pubGet.exitCode != 0) {
    throw StateError('pub get failed: ${pubGet.stdout}${pubGet.stderr}');
  }
  final analyze = Process.runSync('dart', [
    'analyze',
    '--fatal-infos',
    'lib/probe.dart',
  ], workingDirectory: dir.path);
  return (
    exitCode: analyze.exitCode,
    output: '${analyze.stdout}${analyze.stderr}',
  );
}

void main() {
  const builder = SampleValueAstBuilder();

  test(r'the $type null-row key and the price$cents samples compile clean under --fatal-infos', () {
    final emitted = ContractTestAstEmitter().emit(_escapingSpec());

    // Extract the null-row key literal from the real emission:
    // `...Wire['<key>'] = null;` for the nullable $type field.
    final keyMatch = RegExp(r"\[('(?:[^'\\]|\\.)*')\]\s*=\s*null;")
        .firstMatch(emitted);
    expect(keyMatch, isNotNull, reason: 'no null-row key literal in emission');
    final keyLiteral = keyMatch!.group(1)!;

    // The sample values, from the sample builder (the same AST the emitter
    // uses for string samples).
    final pair = builder.buildPair(
      _stringField(r'price$cents', r'price$cents'),
    );
    final sampleBaseline = _source(pair.baseline);
    final sampleMutated = _source(pair.mutated);

    // A bare interpolation (`'$type'`, `'price$cents-alpha-0'`) is exactly the
    // bug: these must analyze clean as faithful string literals.
    final probe =
        '''
const String _k = $keyLiteral;
const String _s1 = $sampleBaseline;
const String _s2 = $sampleMutated;
void main() { print([_k, _s1, _s2]); }
''';
    final result = _analyzeProbe(probe);
    expect(
      result.exitCode,
      0,
      reason:
          r'emitted $type/price$cents literals do not analyze clean under '
          '--fatal-infos (the #1518 interpolation bug):\n${result.output}',
    );

    // And the emitted source carries the key in a null-row at all.
    expect(emitted, contains('= null;'), reason: 'no null-row emitted');
  });

  test(r'a non-nullable string field named a$b also emits a clean sample', () {
    final pair = builder.buildPair(_stringField(r'a$b', r'a$b'));
    final probe =
        '''
const String _s1 = ${_source(pair.baseline)};
const String _s2 = ${_source(pair.mutated)};
void main() { print([_s1, _s2]); }
''';
    final result = _analyzeProbe(probe);
    expect(
      result.exitCode,
      0,
      reason:
          r'a$b sample literals do not analyze clean under --fatal-infos:'
          '\n'
          '${result.output}',
    );
  });
}
