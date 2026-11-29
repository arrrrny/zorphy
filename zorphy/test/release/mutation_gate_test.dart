import 'dart:io';

import 'package:test/test.dart';

/// 100% mutation merge gate (issue #423, AC3 of epic #415).
///
/// The TDD gate is only real if the mutation score is enforced, not baselined:
/// a PR that touches the runtime-scope lib sources MUST carry evidence that the
/// scoped mutation sweep still kills 100% of the runtime mutants. The gate
/// logic lives in `scripts/mutation_gate.sh` (a standalone, testable bash
/// script) so CI and this test exercise the SAME code path.
///
/// The score evidence is the committed `mutation-test-report.xml`: the gate
/// reads the report's `detected` / `undetected` / `timeout` totals and fails
/// closed below 100% — a missing, stale or gapped report is a gap, never an
/// assumption. These tests build a throwaway git repo with a synthetic
/// xunit report and assert the script's verdict on each shape.
///
/// The gate's own behaviour is covered here (run in the test job); the
/// `mutation_gate` CI job runs the same script against the real PR diff and
/// the freshly generated report.

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory(
  '${Directory.current.path}/..',
).resolveSymbolicLinksSync();

/// Runs [command] in [root], returning the trimmed stdout.
String _run(Directory root, List<String> command) {
  final result = Process.runSync(
    command.first,
    command.sublist(1),
    workingDirectory: root.path,
  );
  if (result.exitCode != 0) {
    fail(
      'command failed (${result.exitCode}): ${command.join(' ')}\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
  return (result.stdout as String).trim();
}

void _git(Directory root, List<String> args) => _run(root, ['git', ...args]);

/// Writes [content] to [relative] under [root], creating parents.
void _write(Directory root, String relative, String content) {
  File('${root.path}/$relative')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}

/// A synthetic xunit mutation report with the given totals, in mutation_test's
/// real shape: one `<testsuite>` per mutation rule, each with its own
/// tests/failures/errors totals (the gate sums across all suites).
String _xunitReport({int tests = 10, int failures = 0, int errors = 10}) {
  final killed = failures + errors;
  return '''<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite id="0" name="builtin.and" tests="4" failures="${killed > 4 ? 4 : killed}" errors="0" time="1.0">
    <testcase name="m0" classname="lib/src/placeholder.dart" time="0.1"/>
  </testsuite>
  <testsuite id="1" name="builtin.op.eq" tests="${tests - 4}" failures="${killed > 4 ? killed - 4 : 0}" errors="0" time="1.0">
    <testcase name="m1" classname="lib/src/placeholder.dart" time="0.1"/>
  </testsuite>
</testsuites>
''';
}

void main() {
  group('mutation gate (issue #423)', () {
    late Directory root;
    late String gateScript;

    setUp(() {
      gateScript = '$_repoRoot/scripts/mutation_gate.sh';
      root = Directory.systemTemp.createTempSync('zorphy_mutation_gate_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      // A base commit so the gate has a diff base (the PR's base).
      _write(root, 'zorphy/lib/src/placeholder.dart', '// base\n');
      _write(root, 'README.md', '# base\n');
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'base']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    /// Commits [files] (relative path -> content) and returns the commit sha.
    String commit(Map<String, String> files, String message) {
      for (final entry in files.entries) {
        _write(root, entry.key, entry.value);
      }
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', message]);
      return _run(root, ['git', 'rev-parse', 'HEAD']);
    }

    /// Runs the gate script against [base]..[head] in [root]. The report path
    /// is relative to the repo (cwd), matching the committed
    /// `zorphy/mutation-test-report.xml` the CI job generates.
    ProcessResult runGate(String base, String head) => Process.runSync('bash', [
      gateScript,
      '--base',
      base,
      '--head',
      head,
      '--report',
      'zorphy/mutation-test-report.xml',
    ], workingDirectory: root.path);

    test('a runtime-scope lib change with a 100% report PASSES the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, fully killed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(),
      }, 'feat: runtime lib change with a 100% report');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a runtime-scope lib change with a 100% report must pass:\n$out',
      );
      expect(out, contains('100%'));
    });

    test('a runtime-scope lib change with an undetected mutant FAILS', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, survivor\n',
        'zorphy/mutation-test-report.xml': _xunitReport(
          tests: 10,
          failures: 0,
          errors: 9,
        ),
      }, 'feat: runtime lib change with a survivor');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a surviving mutant must fail the gate:\n$out',
      );
      expect(
        out,
        contains('undetected'),
        reason: 'the failure must name the undetected mutant:\n$out',
      );
    });

    test('a runtime-scope lib change with a timeout FAILS', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, timeout\n',
        // A timeout is recorded as an error on its testcase by mutation_test;
        // the xunit totals alone cannot distinguish it, so the gate also
        // greps the report for the timeout marker mutation_test emits.
        'zorphy/mutation-test-report.xml':
            _xunitReport(tests: 10, failures: 0, errors: 9).replaceFirst(
              '<testcase name="synthetic"/>',
              '<testcase name="timeout-mutant"><error message="timeout"/></testcase>',
            ),
      }, 'feat: runtime lib change with a timeout');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a timed-out mutant must fail the gate:\n$out',
      );
    });

    test('a runtime-scope lib change with NO report FAILS closed', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, no report\n',
      }, 'feat: runtime lib change without a report');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a missing report must fail the gate (fail closed):\n$out',
      );
      expect(
        out,
        contains('report'),
        reason: 'the failure must name the missing report:\n$out',
      );
    });

    test('a lib change OUTSIDE the runtime scope is exempt', () {
      // Proof-layer files (emission/, generation/, parser/…) are excluded
      // from mutation by declared scope; a PR touching only those passes.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/emission/placeholder.dart': '// proof layer only\n',
      }, 'feat: proof-layer lib change only');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a proof-layer-only change must pass the gate:\n$out',
      );
    });

    test('a test-only change (no lib touch) is exempt', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/test/runtime/example_test.dart': '// new test only\n',
      }, 'test: add a test, no lib change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a PR that does not touch lib/ must pass the gate:\n$out',
      );
    });
  });
}
