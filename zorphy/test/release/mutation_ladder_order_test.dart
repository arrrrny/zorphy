import 'dart:io';

import 'package:test/test.dart';

/// Pins the #1441 mutation-ladder order in
/// `scripts/mutation_test_command.sh`:
///
///   Rung 1 (cheap `--exclude-tags analyzer` pass) -> fast pure-unit rungs
///   (CLI, annotation suite, the promoted emitters' paired tests) -> the
///   analyzer pass (`--tags analyzer`) -> the heavy contract/evaluated suite
///   strictly last.
///
/// Before the fix the script ran `--tags analyzer` inside Rung 1 with no fast
/// rungs before it and no contract rung, so every mutant paid the ~76 s
/// analyzer pass before the cheap rungs could kill it and the ~2 m contract
/// test last. This test fails on that unfixed script and passes on the fixed
/// one, so the misordering cannot regress silently.
///
/// Comment lines are stripped before ordering so only real code counts.

String _script() => File(
  '${Directory.current.parent.path}/scripts/'
  'mutation_test_command.sh',
).readAsStringSync();

/// The script with comment lines removed, so indexOf sees code only.
/// This is a bash script, so its comments start with `#`.
String _code(String src) => src
    .split('\n')
    .where((line) => !line.trimLeft().startsWith('#'))
    .join('\n');

void main() {
  group('mutation ladder order (#1441)', () {
    test(
      'Rung 1 (cheap exclude-analyzer) runs before the fast pure-unit rungs',
      () {
        final code = _code(_script());
        final rung1 = code.indexOf('--exclude-tags analyzer');
        final cli = code.indexOf('test/cli/commands');
        expect(
          rung1,
          greaterThanOrEqualTo(0),
          reason: 'Rung 1 (--exclude-tags analyzer) missing from the ladder',
        );
        expect(
          cli,
          greaterThanOrEqualTo(0),
          reason: 'the CLI fast pure-unit rung is missing from the ladder',
        );
        expect(
          rung1,
          lessThan(cli),
          reason: 'Rung 1 must run before the CLI fast pure-unit rung',
        );
      },
    );

    test('fast pure-unit rungs run before the analyzer pass', () {
      final code = _code(_script());
      final annotation = code.indexOf('mutation_annotation_suite.sh');
      final paired = code.indexOf('polymorphic_matcher_emitter_test.dart');
      final analyzer = code.indexOf('--tags analyzer');
      expect(
        annotation,
        greaterThanOrEqualTo(0),
        reason: 'the annotation fast rung is missing from the ladder',
      );
      expect(
        paired,
        greaterThanOrEqualTo(0),
        reason: 'the promoted emitters paired rung is missing from the ladder',
      );
      expect(
        analyzer,
        greaterThanOrEqualTo(0),
        reason: 'the analyzer rung is missing from the ladder',
      );
      expect(
        annotation,
        lessThan(analyzer),
        reason: 'the annotation rung must precede the analyzer pass',
      );
      expect(
        paired,
        lessThan(analyzer),
        reason:
            'the promoted emitters paired rung must precede the analyzer pass',
      );
    });

    test('the heavy contract/evaluated suite runs strictly last', () {
      final code = _code(_script());
      final analyzer = code.indexOf('--tags analyzer');
      final contract = code.indexOf('zorphy_mcp_server_contract_test.dart');
      expect(
        analyzer,
        greaterThanOrEqualTo(0),
        reason: 'the analyzer rung is missing from the ladder',
      );
      expect(
        contract,
        greaterThanOrEqualTo(0),
        reason: 'the heavy contract rung is missing from the ladder',
      );
      expect(
        contract,
        greaterThan(analyzer),
        reason: 'the contract suite must run after the analyzer pass (strictly last)',
      );
    });
  });
}
