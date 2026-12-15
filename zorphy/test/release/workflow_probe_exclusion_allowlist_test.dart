import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// `.github/workflows/mutation-ratchet.yaml` validates `probe_exclusion` with a
/// shell allowlist before it reaches `scripts/probe_exclusion.sh`. The value is
/// dispatcher-controlled input on a `contents: write` workflow, so the
/// allowlist is a security control: this test runs the workflow's own block
/// against the accept/reject table instead of leaving it exercised by hand in a
/// PR description.
void main() {
  final workflow = File(
    '${Directory.current.parent.path}/.github/workflows/mutation-ratchet.yaml',
  );

  late Directory work;
  late String validateScript;

  setUpAll(() {
    final doc = loadYaml(workflow.readAsStringSync()) as YamlMap;
    final steps =
        ((doc['jobs'] as YamlMap)['probe'] as YamlMap)['steps'] as YamlList;
    final validate =
        (steps as Iterable).cast<YamlMap>().firstWhere(
              (step) => step['name'] == 'Validate probe_exclusion',
            )['run']
            as String;
    work = Directory.systemTemp.createTempSync('probe-exclusion-allowlist-');
    validateScript = '${work.path}/validate.sh';
    File(validateScript).writeAsStringSync('PROBE_EXCLUSION=\$1\n$validate');
  });

  tearDownAll(() {
    if (work.existsSync()) work.deleteSync(recursive: true);
  });

  /// Runs the workflow's own validation block against [value] and returns its
  /// exit code, so the table cannot drift from the YAML it guards.
  int validateValue(String value) =>
      Process.runSync('bash', [validateScript, value]).exitCode;

  test('accepts repo-relative paths', () {
    for (final value in <String>[
      '',
      'zorphy/lib/src/emission/lens_emitter.dart',
      'zorphy_annotation/lib/annotations.dart',
      'a-b_c.d/e',
    ]) {
      expect(
        validateValue(value),
        0,
        reason: 'expected "$value" to be accepted',
      );
    }
  });

  test('rejects flags, absolute paths and dot segments', () {
    for (final value in <String>[
      '-x',
      '--timeout',
      '/abs/path.dart',
      'zorphy/lib/',
      'zorphy/lib/../etc/passwd',
      r'$(touch pwned)',
      'zorphy/lib/a b.dart',
      'zorphy/lib/a;b.dart',
      'zorphy/lib/a"b.dart',
    ]) {
      expect(
        validateValue(value),
        isNot(0),
        reason: 'expected "$value" to be rejected',
      );
    }
  });
}
