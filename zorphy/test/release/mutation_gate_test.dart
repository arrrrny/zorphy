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
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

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

/// A synthetic xunit mutation report in mutation_test's REAL shape
/// (`xunit_report.dart` + `file_mutation_results.dart`): one `<testsuite>` per
/// mutation rule, each carrying its own `tests`/`failures`/`errors` totals
/// (the gate sums across all suites). The per-suite attributes are
/// `failures = undetectedCount` (survivors — tests passed anyway) and
/// `errors = blockedCount` (timeout + notCovered); a KILLED mutant carries no
/// failure/error child, so `killed = tests - failures - errors`. The defaults
/// describe a 100%-kill report (0 failures, 0 errors). Mirroring the real
/// schema here is what makes a future verdict inversion turn this suite red.
/// The per-shard config `--emit-shard-config <spec> <path>` writes: one
/// `<file>` per source the slice owns, nothing else.
String _shardConfig(List<String> files) =>
    '<mutations version="1.2"><files>'
    '${files.map((String f) => '<file>$f</file>').join()}'
    '</files></mutations>';

String _xunitReport({int tests = 10, int failures = 0, int errors = 0}) {
  // Split the totals across two rule suites, keeping each suite's
  // failures + errors within its own test count (as the real tool does).
  final firstTests = tests > 4 ? 4 : tests;
  final secondTests = tests - firstTests;
  final firstFailures = failures > firstTests ? firstTests : failures;
  final secondFailures = failures - firstFailures;
  final firstErrors = errors > (firstTests - firstFailures)
      ? firstTests - firstFailures
      : errors;
  final secondErrors = errors - firstErrors;
  return '''<?xml version="1.0" encoding="UTF-8"?>
<testsuites>
  <testsuite id="0" name="builtin.and" tests="$firstTests" failures="$firstFailures" errors="$firstErrors" time="1.0">
    <testcase name="Line1_builtin_and_0" classname="lib/src/placeholder.dart" time="0.1"/>
  </testsuite>
  <testsuite id="1" name="builtin.op.eq" tests="$secondTests" failures="$secondFailures" errors="$secondErrors" time="1.0">
    <testcase name="Line2_builtin_op_eq_0" classname="lib/src/placeholder.dart" time="0.1"/>
  </testsuite>
</testsuites>
''';
}

/// A synthetic HTML completeness report in mutation_test 1.8.1's real shape:
/// each file row spans multiple lines and nests a detection-rate table. The
/// nested `</tr>` must not end the file row before its counts are read.
String _htmlReport({
  List<String> zeroFiles = const [],
  String count = '0 / 0',
}) {
  final rows = zeroFiles
      .map(
        (path) =>
            '''<tr><td width="60%" class="FileLink"><a href="$path.html">$path</a></td>
  <td class="ItemReport" width="10%">
  <table width="100%" cellpadding="0" border="1"><tr>
    <td class="barHi" width="100.0%" height="10"></td>
    <td class="barBg" width="0.0%" height="10"></td>
  </tr></table>
  </td>
  <td class="ItemReportHigh" width="10%">100.0 %</td>
  <td class="ItemReportHigh" width="10%">$count</td>
  <td class="ItemReportHigh" width="10%">$count</td>
</tr>''',
      )
      .join('\n');
  return '<html><body><table><tbody>\n$rows\n</tbody></table></body></html>';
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
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '</files></mutations>',
      );
      _write(root, 'zorphy/mutation-test-report.html', _htmlReport());
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'base']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    /// Commits [files] (relative path -> content) and returns the commit sha.
    String commit(Map<String, String> files, String message) {
      for (final entry in files.entries) {
        _write(root, entry.key, entry.value);
      }
      // A real sweep writes the HTML completeness report alongside the xunit in
      // the SAME run and then records the exact HEAD in mutation-run.head.
      if (files.containsKey('zorphy/mutation-test-report.xml') &&
          !files.containsKey('zorphy/mutation-test-report.html')) {
        _write(root, 'zorphy/mutation-test-report.html', _htmlReport());
      }
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', message]);
      final head = _run(root, ['git', 'rev-parse', 'HEAD']);
      if (files.containsKey('zorphy/mutation-test-report.xml') &&
          !files.containsKey('zorphy/mutation-run.head')) {
        _write(root, 'zorphy/mutation-run.head', head);
      }
      return head;
    }

    /// Runs the gate script against [base]..[head] in [root]. The report path
    /// is relative to the repo (cwd), matching the committed
    /// `zorphy/mutation-test-report.xml` the CI job generates.
    ProcessResult runGate(
      String base,
      String head, {
      bool requireReport = false,
    }) => Process.runSync('bash', [
      gateScript,
      '--base',
      base,
      '--head',
      head,
      '--report',
      'zorphy/mutation-test-report.xml',
      if (requireReport) '--require-report',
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
        // A survivor is recorded in `failures` (undetectedCount).
        'zorphy/mutation-test-report.xml': _xunitReport(
          tests: 10,
          failures: 9,
          errors: 0,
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
        // A timeout (or not-covered mutant) is recorded in `errors`
        // (blockedCount); the gate must treat it as not-killed, so it fails.
        'zorphy/mutation-test-report.xml': _xunitReport(
          tests: 10,
          failures: 0,
          errors: 9,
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

    test('a 100% report missing a scoped source file FAILS closed', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, fully killed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(),
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '<file>lib/src/other.dart</file>'
            '</files></mutations>',
      }, 'feat: runtime lib change with an incomplete report');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a report that omits a scoped file must fail:\n$out',
      );
      expect(out, contains('lib/src/other.dart'));
      expect(out, contains('every scoped source file'));
    });

    test('a zero-mutant scoped file with HTML 0/0 evidence PASSES', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, fully killed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(),
        'zorphy/mutation-test-report.html': _htmlReport(
          zeroFiles: ['lib/src/other.dart'],
        ),
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '<file>lib/src/other.dart</file>'
            '</files></mutations>',
      }, 'feat: runtime lib change with a zero-mutant scoped file');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a fresh HTML 0/0 row must prove a zero-mutant file ran:\n$out',
      );
    });

    test('a nonzero HTML row does not count as zero-mutant evidence', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, fully killed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(),
        'zorphy/mutation-test-report.html': _htmlReport(
          zeroFiles: ['lib/src/other.dart'],
          count: '1 / 1',
        ),
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '<file>lib/src/other.dart</file>'
            '</files></mutations>',
      }, 'feat: runtime lib change with incomplete zero-mutant evidence');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'nonzero evidence must fail:\n$out',
      );
      expect(out, contains('lib/src/other.dart'));
    });

    test('a mutation report bound to another HEAD FAILS closed', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, fully killed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(),
        'zorphy/mutation-test-report.html': _htmlReport(
          zeroFiles: ['lib/src/other.dart'],
        ),
        'zorphy/mutation-run.head': base,
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '<file>lib/src/other.dart</file>'
            '</files></mutations>',
      }, 'feat: runtime lib change with a stale mutation report');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a report from another commit must fail closed:\n$out',
      );
      expect(out, contains('does not match HEAD'));
    });

    test('a lib change OUTSIDE the runtime scope is exempt', () {
      // Proof-layer sources are excluded from mutation by declaration: the gate
      // script passes `--exclude` for each one, and 0.6.0 decides membership
      // from `--lib-path` minus `--exclude` rather than from the scope's file
      // list. So the fixture is a path the declaration really names — a lib
      // change inside an excluded proof-layer file, which owes no evidence.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/emission/entity_fields_generator.dart':
            '// proof layer only\n',
      }, 'feat: proof-layer lib change only');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a proof-layer-only change must pass the gate:\n$out',
      );
    });

    test('an in-scope emission emitter change is NOT exempt', () {
      // mutation-scope.xml mutates emitter.dart and polymorphic_patch_emitter.dart;
      // the gate must NOT blanket-exclude emission/, so a change to one of
      // these runtime-covered emitters requires a report (fails closed here).
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/emission/emitter.dart': '// changed emitter\n',
      }, 'feat: in-scope emission emitter change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'an in-scope emission emitter change must require a report:\n$out',
      );
    });

    test(
      '--require-report fails closed for a test-only change without a report',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/test/runtime/example_test.dart': '// test only\n',
        }, 'test: test-only change without a mutation report');

        final result = runGate(base, head, requireReport: true);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          isNot(0),
          reason: 'forced verification must fail:\n$out',
        );
        expect(out, contains('no mutation report'));
      },
    );

    test(
      '--require-report verifies a complete report for a test-only change',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/test/runtime/example_test.dart': '// test only\n',
          'zorphy/mutation-test-report.xml': _xunitReport(),
        }, 'test: test-only change with a complete mutation report');

        final result = runGate(base, head, requireReport: true);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          0,
          reason: 'forced complete verification must pass:\n$out',
        );
      },
    );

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

    test('per-tree --lib-path/--scope invocations gate sibling packages', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      // P5 prep (specs/440): zorphy_migrator is not in the default trees, so
      // the default invocation must stay blind to it, while an invocation
      // pinned to the migrator tree gates it with its own scope + report.
      final head = commit({
        'zorphy_migrator/lib/src/mapping.dart': '// changed, fully killed\n',
        'zorphy_migrator/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/placeholder.dart</file>'
            '</files></mutations>',
      }, 'feat: migrator lib change');
      expect(
        runGate(base, head).exitCode,
        0,
        reason: 'the default zorphy trees must not react to a sibling package',
      );

      ProcessResult runMigratorGate(String reportPath) =>
          Process.runSync('bash', [
            gateScript,
            '--base',
            base,
            '--head',
            head,
            '--scope',
            'zorphy_migrator/mutation-scope.xml',
            '--lib-path',
            'zorphy_migrator/lib',
            '--report',
            reportPath,
          ], workingDirectory: root.path);

      final missing = runMigratorGate(
        'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
      );
      expect(
        missing.exitCode,
        1,
        reason:
            'a migrator lib change with no report fails closed:\n'
            '${missing.stdout}\n${missing.stderr}',
      );

      _write(
        root,
        'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
        _xunitReport(),
      );
      _write(
        root,
        'zorphy_migrator/mutation-out/mutation-test-report.html',
        _htmlReport(),
      );
      _write(root, 'zorphy_migrator/mutation-out/mutation-run.head', head);
      final gated = runMigratorGate(
        'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
      );
      final gatedOut = '${gated.stdout}\n${gated.stderr}';
      expect(
        gated.exitCode,
        0,
        reason:
            'the per-tree invocation must pass on a 100% report:\n'
            '$gatedOut',
      );
      expect(
        gatedOut,
        contains('100% of 10 mutants'),
        reason: 'the per-tree report must be the one parsed:\n$gatedOut',
      );
    });

    test(
      'per-tree --require-report validates the report on a scope-only change',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        // P5 adoption (specs/440): a row is adopted by a commit that changes
        // ONLY mutation-scope.xml (adds a file row) + a runtime test — the
        // adopted lib file already exists, so CHANGED_RUNTIME is empty. Without
        // --require-report the per-tree gate short-circuits to pass without
        // reading the report; with it the report must be present and 100%.
        final head = commit({
          'zorphy_migrator/mutation-scope.xml':
              '<mutations version="1.2"><files>'
              '<file>lib/src/placeholder.dart</file>'
              '</files></mutations>',
          'zorphy_migrator/test/runtime/placeholder_test.dart':
              '// runtime suite that kills the row\n',
        }, 'test: adopt a migrator scope row (scope + test only)');

        ProcessResult runMigratorGate(
          String reportPath, {
          bool require = false,
        }) => Process.runSync('bash', [
          gateScript,
          '--base',
          base,
          '--head',
          head,
          '--scope',
          'zorphy_migrator/mutation-scope.xml',
          '--lib-path',
          'zorphy_migrator/lib',
          '--report',
          reportPath,
          if (require) '--require-report',
        ], workingDirectory: root.path);

        final missing = runMigratorGate(
          'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
          require: true,
        );
        expect(
          missing.exitCode,
          1,
          reason:
              'a scope-only adoption with --require-report and no report '
              'must fail closed:\n${missing.stdout}\n${missing.stderr}',
        );

        _write(
          root,
          'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
          _xunitReport(),
        );
        _write(
          root,
          'zorphy_migrator/mutation-out/mutation-test-report.html',
          _htmlReport(),
        );
        _write(root, 'zorphy_migrator/mutation-out/mutation-run.head', head);
        final gated = runMigratorGate(
          'zorphy_migrator/mutation-out/mutation-test.xunit.xml',
          require: true,
        );
        final gatedOut = '${gated.stdout}\n${gated.stderr}';
        expect(
          gated.exitCode,
          0,
          reason:
              'a scope-only adoption with --require-report must pass on a '
              '100% report:\n$gatedOut',
        );
        expect(
          gatedOut,
          contains('100% of 10 mutants'),
          reason: 'the scope-only report must be the one parsed:\n$gatedOut',
        );
      },
    );

    // Shard mode (specs/440 CI split): the aggregate scope is too slow for one
    // job, so CI sweeps disjoint sorted-modulo shards and gates each with
    // `--shard i/n`; `--emit-shard-config` gives the sweep job the exact shard
    // manifest so sweep and gate partition identically.

    test('a shard report passes its own scope and fails full mode', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      // Sorted: aaa(idx0), mmm(idx1), zzz(idx2) — n=2 puts mmm alone in shard 1.
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(tests: 6)
            .replaceAll('lib/src/placeholder.dart', 'lib/src/mmm.dart'),
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/aaa.dart</file>'
            '<file>lib/src/mmm.dart</file>'
            '<file>lib/src/zzz.dart</file>'
            '</files></mutations>',
        // The config `--emit-shard-config <spec> <path>` writes, and the only
        // thing 0.6.0 will grade against an existing report: `--shard` stays for
        // sweeping, because re-deriving the partition at grading time disagrees
        // with a weighted sweep and reds every shard.
        'zorphy/shard-1.xml': _shardConfig(['lib/src/mmm.dart']),
        'zorphy/shard-0.xml': _shardConfig([
          'lib/src/aaa.dart',
          'lib/src/zzz.dart',
        ]),
      }, 'feat: runtime lib change gated per shard');

      ProcessResult runScope(String shardConfig) => Process.runSync('bash', [
        gateScript,
        '--base',
        base,
        '--head',
        head,
        '--report',
        'zorphy/mutation-test-report.xml',
        '--require-report',
        '--scope',
        shardConfig,
      ], workingDirectory: root.path);

      final mine = runScope('zorphy/shard-1.xml');
      final mineOut = '${mine.stdout}\n${mine.stderr}';
      expect(mine.exitCode, 0, reason: 'the owning shard must pass:\n$mineOut');
      final other = runScope('zorphy/shard-0.xml');
      final otherOut = '${other.stdout}\n${other.stderr}';
      expect(
        other.exitCode,
        isNot(0),
        reason: 'a shard must not accept another shard\'s report:\n$otherOut',
      );
      expect(otherOut, contains('lib/src/aaa.dart'));
      final full = runGate(base, head, requireReport: true);
      expect(
        full.exitCode,
        isNot(0),
        reason: 'the same partial report must still fail full-scope mode',
      );
    });

    test('a shard owning only zero-mutant files passes with 0/0 evidence', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      // Sorted: aaa(idx0)->shard 0, zzz(idx1)->shard 1. zzz is a pure barrel.
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed\n',
        'zorphy/mutation-test-report.xml': _xunitReport(tests: 0),
        'zorphy/mutation-test-report.html': _htmlReport(
          zeroFiles: ['lib/src/zzz.dart'],
        ),
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2"><files>'
            '<file>lib/src/aaa.dart</file>'
            '<file>lib/src/zzz.dart</file>'
            '</files></mutations>',
        'zorphy/shard-1.xml': _shardConfig(['lib/src/zzz.dart']),
        'zorphy/shard-0.xml': _shardConfig(['lib/src/aaa.dart']),
      }, 'test: barrel-only shard with empty sweep');

      ProcessResult runScope(String shardConfig) => Process.runSync('bash', [
        gateScript,
        '--base',
        base,
        '--head',
        head,
        '--report',
        'zorphy/mutation-test-report.xml',
        '--require-report',
        '--scope',
        shardConfig,
      ], workingDirectory: root.path);

      final result = runScope('zorphy/shard-1.xml');
      final out = '${result.stdout}\n${result.stderr}';
      expect(
        result.exitCode,
        0,
        reason: 'an all-zero shard must pass on its HTML 0/0 rows:\n$out',
      );
      expect(out, contains('zero-mutant files'));

      // The same empty report cannot waive shard 0 (aaa has no 0/0 evidence).
      final notMine = runScope('zorphy/shard-0.xml');
      expect(
        notMine.exitCode,
        isNot(0),
        reason: 'missing 0/0 evidence must fail closed for the owning shard',
      );
    });

    test('--emit-shard-config writes exactly the shard\'s manifest', () {
      final out0 = 'zorphy/shard-0.xml';
      final out1 = 'zorphy/shard-1.xml';
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '<file>lib/src/zzz.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh'
            '</command>\n'
            '</commands>\n'
            '</mutations>\n',
      );
      ProcessResult emit(String shard, String path) => Process.runSync('bash', [
        gateScript,
        '--emit-shard-config',
        shard,
        path,
      ], workingDirectory: root.path);
      final e0 = emit('0/2', out0);
      final e1 = emit('1/2', out1);
      expect(e0.exitCode, 0, reason: e0.stderr.toString());
      expect(e1.exitCode, 0, reason: e1.stderr.toString());
      final text0 = File('${root.path}/$out0').readAsStringSync();
      final text1 = File('${root.path}/$out1').readAsStringSync();
      expect(text0, contains('lib/src/aaa.dart'));
      expect(text0, contains('lib/src/zzz.dart'));
      expect(text0, isNot(contains('lib/src/mmm.dart')));
      expect(text1, contains('lib/src/mmm.dart'));
      expect(text1, isNot(contains('lib/src/aaa.dart')));
      expect(text1, contains('mutation_test_command.sh'));
    });

    test('an emitted shard from the package names a sibling from the root', () {
      // The engine re-spells a cross-package manifest from the repository
      // root, and zorphy_annotation is a sibling INSIDE this repo. The
      // workflow emits from the package so `../zorphy_annotation` resolves to
      // that sibling; emitted from the root it resolves one directory above
      // the checkout and every shard dies on `Input file ... not found`.
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>../zorphy_annotation/lib/src/bbb.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh'
            '</command>\n'
            '</commands>\n'
            '</mutations>\n',
      );
      _write(root, 'zorphy/lib/src/aaa.dart', '// aaa\n');
      _write(root, 'zorphy_annotation/lib/src/bbb.dart', '// bbb\n');
      final result = Process.runSync('bash', [
        gateScript,
        '--scope',
        'mutation-scope.xml',
        '--emit-shard-config',
        '0/1',
        'shard-cross.xml',
      ], workingDirectory: '${root.path}/zorphy');
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final text = File('${root.path}/zorphy/shard-cross.xml')
          .readAsStringSync();
      expect(text, contains('<file>zorphy/lib/src/aaa.dart</file>'));
      expect(text, contains('<file>zorphy_annotation/lib/src/bbb.dart</file>'));
      expect(text, isNot(contains('<file>..')));
      expect(
        text,
        contains('working-directory="zorphy"'),
        reason: 'the sweep starts at the root and the tests run in zorphy/',
      );
    });

    test('the root sweep helper resolves the pinned mutation_test', () {
      // A sweep of an emitted config runs from the checkout root, where
      // `zuraffa_mutation_test` is not a dependency of the root package. The
      // helper resolves it through zorphy's own package config.
      final result = Process.runSync('bash', [
        '$_repoRoot/scripts/mutation_test_from_root.sh',
        '--help',
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect('${result.stdout}', contains('mutation-test version:'));
    });

    test('a weighted partition isolates the whale instead of a pinned shard', () {
      // A file's mass, not its name, decides where it lands: the census table
      // (`--measure-weights`) feeds `--weights`, and the partition is LPT. A
      // hard-coded "dedicated shard" for one path cannot survive a rename or a
      // scope change, which is why the pin is gone — the whale still gets a
      // shard to itself, because that is what its mass demands.
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/merge/declaration_scanner.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '<file>lib/src/zzz.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh'
            '</command>\n'
            '</commands>\n'
            '</mutations>\n',
      );
      _write(
        root,
        'zorphy/weights.txt',
        '# Mutant-mass weights for zmutation_gate\n'
            'lib/src/aaa.dart 1\n'
            'lib/src/merge/declaration_scanner.dart 900\n'
            'lib/src/mmm.dart 1\n'
            'lib/src/zzz.dart 1\n',
      );

      final union = <String>[];
      String? whaleShard;
      for (var shard = 0; shard < 4; shard++) {
        final out = 'zorphy/weighted-shard-$shard.xml';
        final emit = Process.runSync('bash', [
          gateScript,
          '--weights',
          'zorphy/weights.txt',
          '--emit-shard-config',
          '$shard/4',
          out,
        ], workingDirectory: root.path);
        expect(emit.exitCode, 0, reason: emit.stderr.toString());
        final text = File('${root.path}/$out').readAsStringSync();
        union.addAll(
          RegExp(r'<file>([^<]*)</file>')
              .allMatches(text)
              .map((m) => m.group(1)!),
        );
        if (text.contains('lib/src/merge/declaration_scanner.dart')) {
          whaleShard = text;
        }
      }

      union.sort((a, b) => a.compareTo(b));
      final scope =
          RegExp(r'<file>([^<]*)</file>')
              .allMatches(
                File('${root.path}/zorphy/mutation-scope.xml')
                    .readAsStringSync(),
              )
              .map((m) => m.group(1)!)
              .toList()
            ..sort((a, b) => a.compareTo(b));
      expect(union, scope, reason: 'weighted shard union must equal scope');

      expect(
        whaleShard,
        isNotNull,
        reason: 'the whale must appear in exactly one weighted shard',
      );
      expect(
        whaleShard,
        isNot(contains('lib/src/aaa.dart')),
        reason: 'a 900-mutant file must not share a shard with a 1-mutant file',
      );
      expect(whaleShard, isNot(contains('lib/src/mmm.dart')));
      expect(whaleShard, isNot(contains('lib/src/zzz.dart')));
    });

    test('--emit-changed-config writes the slice a range touches, not the scope', () {
      // The push half of the gate. `dart.yml` used to sweep the whole scope on
      // every push to master — 60 files at ~35 s per mutant, which took 6h00m14s
      // on run 47929198142 and hit GitHub's per-job cap, so the run ended
      // cancelled with no verdict. A push now sweeps the range it pushed; this
      // test pins the manifest that decision reads.
      final scope =
          '<mutations version="1.2">\n'
          '<files>\n'
          '<file>lib/src/aaa.dart</file>\n'
          '<file>lib/src/mmm.dart</file>\n'
          '<file>lib/src/zzz.dart</file>\n'
          '</files>\n'
          '<commands>\n'
          '<command group="test">bash ../scripts/mutation_test_command.sh'
          '</command>\n'
          '</commands>\n'
          '</mutations>\n';
      final base = commit({
        'zorphy/mutation-scope.xml': scope,
        'zorphy/lib/src/aaa.dart': '// aaa\n',
        'zorphy/lib/src/mmm.dart': '// mmm\n',
        'zorphy/lib/src/zzz.dart': '// zzz\n',
      }, 'scope with three files');
      final head = commit({
        'zorphy/lib/src/mmm.dart': '// mmm, changed\n',
      }, 'touch one scoped file');

      final out = 'zorphy/changed-scope.xml';
      final result = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        out,
        '--base',
        base,
        '--head',
        head,
      ], workingDirectory: root.path);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      final text = File('${root.path}/$out').readAsStringSync();
      expect(text, contains('lib/src/mmm.dart'));
      expect(text, isNot(contains('lib/src/aaa.dart')));
      expect(text, isNot(contains('lib/src/zzz.dart')));
      // The command travels with the subset: a slice is swept by the scope's
      // own test command, never a re-derived one.
      expect(text, contains('mutation_test_command.sh'));

      // A range that reaches no scoped file emits nothing and passes: that is
      // the case the workflow turns into "no sweep", not into a red gate.
      final docs = commit({'docs/notes.md': '# notes\n'}, 'docs only');
      final unrelated = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        'zorphy/untouched.xml',
        '--base',
        head,
        '--head',
        docs,
      ], workingDirectory: root.path);
      expect(unrelated.exitCode, 0, reason: unrelated.stderr.toString());
      expect(
        File('${root.path}/zorphy/untouched.xml').existsSync(),
        isFalse,
        reason: 'an untouched range must not emit an empty manifest',
      );
      expect(
        '${unrelated.stdout}${unrelated.stderr}',
        contains('touches no scoped file'),
      );

      // An unresolvable base is a configuration error, never a silent pass.
      final badBase = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        'zorphy/bad.xml',
        '--base',
        'no-such-ref',
        '--head',
        head,
      ], workingDirectory: root.path);
      expect(badBase.exitCode, 2);
    });

    test('--emit-changed-config sweeps a file promoted into the manifest', () {
      // A promotion changes the manifest, not a source. `--emit-changed-config`
      // answers "which changed SOURCES are scoped", so a merge that only
      // re-admits a file emitted nothing and the push twin skipped the sweep
      // (issue #981). The first sweep of a newly scoped file decides whether
      // its assertions exist at all, so it must be in the slice.
      const scope =
          '<mutations version="1.2">\n'
          '<files>\n'
          '<file>lib/src/aaa.dart</file>\n'
          '</files>\n'
          '<commands>\n'
          '<command group="test">bash ../scripts/mutation_test_command.sh'
          '</command>\n'
          '</commands>\n'
          '</mutations>\n';
      final base = commit({
        'zorphy/mutation-scope.xml': scope,
        'zorphy/lib/src/aaa.dart': '// aaa\n',
        // Present from the start, scoped only by the promotion below, so the
        // range touches no SOURCE and the engine's slice is empty.
        'zorphy/lib/src/promoted.dart': '// promoted later\n',
      }, 'scope with one file');
      final head = commit({
        'zorphy/mutation-scope.xml': scope.replaceFirst(
          '<file>lib/src/aaa.dart</file>',
          '<file>lib/src/aaa.dart</file>\n<file>lib/src/promoted.dart</file>',
        ),
      }, 'promote a file into the scope');

      final out = 'zorphy/promoted-scope.xml';
      final result = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        out,
        '--base',
        base,
        '--head',
        head,
      ], workingDirectory: root.path);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      final text = File('${root.path}/$out').readAsStringSync();
      expect(
        text,
        contains('<file>lib/src/promoted.dart</file>'),
        reason: 'the promoted file must be swept, not skipped (#981)',
      );
      expect(
        text,
        isNot(contains('<file>lib/src/aaa.dart</file>')),
        reason: 'only what the range changed is swept',
      );
      expect(
        text,
        contains('mutation_test_command.sh'),
        reason: 'the slice is swept by the scope\'s own command',
      );

      // A manifest edit that judges the same files (a reorder) emits nothing:
      // the file SET, not the manifest's text, is the promotion signal.
      final reordered = commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/promoted.dart</file>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh'
            '</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'reorder only');
      final reorderedOut = 'zorphy/reordered-scope.xml';
      final reorderedResult = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        reorderedOut,
        '--base',
        head,
        '--head',
        reordered,
      ], workingDirectory: root.path);
      expect(
        reorderedResult.exitCode,
        0,
        reason: reorderedResult.stderr.toString(),
      );
      expect(
        File('${root.path}/$reorderedOut').existsSync(),
        isFalse,
        reason: 'a reorder judges the same files and must not schedule a sweep',
      );

      // The promotion is filtered to the trees this gate owns: a manifest entry
      // outside them is the other gate's sweep, not this one's.
      final outside = commit({
        'zorphy/mutation-scope.xml': scope.replaceFirst(
          '<file>lib/src/aaa.dart</file>',
          '<file>lib/src/aaa.dart</file>\n'
              '<file>../zuraffa/lib/src/other.dart</file>',
        ),
      }, 'promote a file outside this gate');
      final outsideOut = 'zorphy/outside-scope.xml';
      final outsideResult = Process.runSync('bash', [
        gateScript,
        '--emit-changed-config',
        outsideOut,
        '--base',
        reordered,
        '--head',
        outside,
      ], workingDirectory: root.path);
      expect(
        outsideResult.exitCode,
        0,
        reason: outsideResult.stderr.toString(),
      );
      expect(
        File('${root.path}/$outsideOut').existsSync(),
        isFalse,
        reason: 'a promotion outside the gate\'s trees is not this sweep\'s',
      );
    });

    test('a cross-package slice is emitted repository-root-relative', () {
      // The shared gate re-spells only when the DOCUMENT it translates escapes
      // the manifest's directory, so the namespace used to flip with the diff:
      // an in-package change stayed package-relative while a sibling change was
      // re-rooted. The adapter normalizes every cross-package slice to the
      // documented repository-root spelling, so one sweep root serves it.
      final scope =
          '<mutations version="1.2">\n'
          '<files>\n'
          '<file>lib/src/aaa.dart</file>\n'
          '<file>../zorphy_annotation/lib/src/bbb.dart</file>\n'
          '</files>\n'
          '<commands>\n'
          '<command group="test">bash ../scripts/mutation_test_command.sh'
          '</command>\n'
          '</commands>\n'
          '</mutations>\n';
      final base = commit({
        'zorphy/mutation-scope.xml': scope,
        'zorphy/lib/src/aaa.dart': '// aaa\n',
        'zorphy_annotation/lib/src/bbb.dart': '// bbb\n',
      }, 'cross-package scope');
      final inPackage = commit({
        'zorphy/lib/src/aaa.dart': '// aaa changed\n',
      }, 'in-package change');
      final sibling = commit({
        'zorphy_annotation/lib/src/bbb.dart': '// bbb changed\n',
      }, 'sibling change');

      for (final (label, from, to, present, absent) in [
        (
          'in-package',
          base,
          inPackage,
          '<file>zorphy/lib/src/aaa.dart</file>',
          '<file>zorphy_annotation/',
        ),
        (
          'sibling',
          inPackage,
          sibling,
          '<file>zorphy_annotation/lib/src/bbb.dart</file>',
          '<file>zorphy/lib/src/aaa.dart</file>',
        ),
      ]) {
        final out = 'zorphy/cross-$label.xml';
        final result = Process.runSync('bash', [
          gateScript,
          '--emit-changed-config',
          out,
          '--base',
          from,
          '--head',
          to,
        ], workingDirectory: root.path);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        final text = File('${root.path}/$out').readAsStringSync();
        expect(text, contains(present), reason: '$label: expected entry');
        expect(text, isNot(contains(absent)), reason: '$label: untouched file');
        expect(
          text,
          contains('working-directory="zorphy"'),
          reason: '$label: a root sweep runs the package commands from zorphy/',
        );
        expect(text, isNot(contains('<file>..')), reason: '$label: no dot-dot');
      }
    });

    test('shard manifests union to exactly the scope manifest', () {
      // Regression for the aggregate-evidence bug: the per-shard
      // `mutation-shard-files` manifest and the scope manifest must be
      // stripped of <file> tags and LC_ALL=C sorted so the union is directly
      // comparable. A tag/format mismatch makes the union look empty and the
      // aggregate check fail closed on a fully-green shard set.
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '<file>lib/src/zzz.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh'
            '</command>\n'
            '</commands>\n'
            '</mutations>\n',
      );
      final union = <String>[];
      for (final shard in ['0/2', '1/2']) {
        final out = 'zorphy/shard-$shard.xml'.replaceAll('/', '-');
        final emit = Process.runSync('bash', [
          gateScript,
          '--emit-shard-config',
          shard,
          out,
        ], workingDirectory: root.path);
        expect(emit.exitCode, 0, reason: emit.stderr.toString());
        final text = File('${root.path}/$out').readAsStringSync();
        // Mirror the workflow's strip + sort exactly.
        final files = RegExp(r'<file>([^<]*)</file>')
            .allMatches(text)
            .map((m) => m.group(1)!)
            .toList();
        union.addAll(files);
      }
      union.sort((a, b) => a.compareTo(b));
      final scope = RegExp(r'<file>([^<]*)</file>')
          .allMatches(
            File('${root.path}/zorphy/mutation-scope.xml').readAsStringSync(),
          )
          .map((m) => m.group(1)!)
          .toList();
      scope.sort((a, b) => a.compareTo(b));
      expect(union, scope, reason: 'shard union must equal the scope manifest');
      expect(union, isNot(isEmpty));
    });

    test('malformed shard specs fail with exit 2', () {
      for (final spec in ['2/2', 'x/6', '1/0', '1-2']) {
        final result = Process.runSync('bash', [
          gateScript,
          '--base',
          'HEAD',
          '--head',
          'HEAD',
          '--require-report',
          '--shard',
          spec,
        ], workingDirectory: root.path);
        expect(
          result.exitCode,
          2,
          reason:
              'shard spec "$spec" must be rejected as a usage error:\n'
              '${result.stdout}\n${result.stderr}',
        );
      }
    });

    test(
      'a sweep outside a git work tree fails closed instead of no-oping',
      () {
        // The shared guard reports a root it cannot discover as a successful
        // no-op: exit 0, wrapped command never run. A sweep writes mutants into
        // real sources, so an undiscoverable root is an error, never a clean
        // sweep — the adapter used to fall back to the target and exit 0.
        final loose = Directory.systemTemp.createTempSync(
          'zorphy_gate_no_git_',
        );
        addTearDown(() => loose.deleteSync(recursive: true));
        final result = Process.runSync('bash', [
          gateScript,
          '--run',
          '${root.path}/zorphy/mutation-scope.xml',
          '--out',
          '${root.path}/zorphy/sweep-out',
        ], workingDirectory: loose.path);
        expect(
          result.exitCode,
          2,
          reason:
              'a sweep outside a git work tree cannot be undone and must be '
              'refused, never reported as a clean no-op:\n'
              '${result.stdout}\n${result.stderr}',
        );
        expect(result.stderr, contains('not a git work tree'));
      },
    );
  });
}
