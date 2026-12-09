import 'dart:io';

import 'package:test/test.dart';

/// `scripts/ci_infra_rerun.sh` — the self-heal step that re-runs what a runner
/// killed.
///
/// A shard that needs two hours is exposed to the runner pool recycling under
/// it, and the job then ends with "The runner has received a shutdown signal"
/// and no verdict at all. This script re-runs exactly those jobs and refuses the
/// two nearby shapes that must keep their red:
///
///   * a log that carries a mutation verdict — a survivor is a finding, and a
///     finding is not re-rolled until it passes;
///   * a job whose `timeout-minutes` cap fired (exit 143 without a shutdown
///     signal) — re-running it spends the same hours on the same cap.
///
/// The filing-adjacent halves are exercised here against a fake `gh`, the way
/// `ci_failure_triage_test.dart` exercises the close query: what is testable
/// without a network is the contract with the runner, and every branch of it is
/// a decision about whether a red PR is allowed to turn green.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/ci_infra_rerun.sh',
  );

  group('ci_infra_rerun.sh usage contract', () {
    test('the script exists and is executable', () {
      expect(script.existsSync(), isTrue);
      final mode = FileStat.statSync(script.path).mode;
      expect(mode & 0x49, isNot(0), reason: 'expected the owner execute bit');
    });

    test('no arguments fails closed with exit 2', () {
      final result = Process.runSync(
        'bash',
        [script.path],
        environment: {'GITHUB_REPOSITORY': ''},
      );

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('--repo'));
    });

    test('a repository that is not owner/name fails closed with exit 2', () {
      final result = Process.runSync('bash', [
        script.path,
        '--repo',
        'zorphy',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('owner'));
    });

    test('an unknown argument fails closed with exit 2', () {
      final result = Process.runSync('bash', [
        script.path,
        '--repo',
        'owner/name',
        '--not-a-flag',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('unknown argument'));
    });

    test('a non-numeric cap fails closed with exit 2', () {
      final result = Process.runSync('bash', [
        script.path,
        '--repo',
        'owner/name',
        '--max-attempts',
        'lots',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('integers'));
    });
  });

  group('ci_infra_rerun.sh re-run decision', () {
    late Directory bin;
    late File ghLog;

    setUp(() {
      bin = Directory.systemTemp.createTempSync('ci-infra-rerun-gh');
      ghLog = File('${bin.path}/gh.log')..writeAsStringSync('');
      final shim = File('${bin.path}/gh')..writeAsStringSync(_fakeGh);
      Process.runSync('chmod', ['+x', shim.path]);
    });

    tearDown(() {
      if (bin.existsSync()) bin.deleteSync(recursive: true);
    });

    ProcessResult run({
      required String logTail,
      String runStatus = 'completed',
      String attempt = '1',
      bool dryRun = true,
    }) => Process.runSync(
      'bash',
      [
        script.path,
        '--repo',
        'owner/name',
        '--since-hours',
        '24',
        if (dryRun) '--dry-run',
      ],
      environment: {
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'FAKE_GH_LOG': ghLog.path,
        'FAKE_GH_LOG_TAIL': logTail,
        'FAKE_GH_RUN_STATUS': runStatus,
        'FAKE_GH_RUN_ATTEMPT': attempt,
        'GITHUB_REPOSITORY': '',
      },
    );

    List<String> ghCalls() => ghLog.readAsLinesSync();

    test('a runner shutdown is re-run', () {
      final result = run(
        logTail:
            '##[error]Process completed with exit code 143.\n'
            '##[error]The runner has received a shutdown signal.',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        result.stdout as String,
        contains('would re-run CI Gate / mutation_gate_shards (4)'),
      );
    });

    test('a log carrying a mutation verdict is left red', () {
      final result = run(
        logTail:
            '##[error]The runner has received a shutdown signal.\n'
            'FAIL — 12 mutant(s) of 231 NOT killed',
      );

      expect(result.exitCode, 0);
      expect(result.stdout as String, contains('skip'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a job-level timeout cap is left red', () {
      final result = run(
        logTail:
            '##[error]Process completed with exit code 143.\n'
            'The job running on runner GitHub Actions 4 has exceeded the '
            'maximum execution time of 200 minutes.',
      );

      expect(result.exitCode, 0);
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a run that is not complete is deferred, not re-run', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        runStatus: 'in_progress',
      );

      expect(result.exitCode, 0);
      expect(result.stdout as String, contains('defer'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a run at the attempt cap is skipped, so a repeat is a finding', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        attempt: '3',
      );

      expect(result.exitCode, 0);
      expect(result.stdout as String, contains('--max-attempts'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a real re-run asks gh for exactly the failed job', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        dryRun: false,
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('re-ran'));
      expect(
        ghCalls(),
        contains('run rerun --job 999 --repo owner/name'),
        reason: 'the re-run must name the job, never re-run the whole run',
      );
    });
  });
}

/// A `gh` that answers the three calls this script makes.
///
/// The script reads `run list` (tsv), `run view --json jobs` (tsv) and the job
/// log through `api`, then optionally calls `run rerun`. Every answer is
/// steerable through the environment so one shim covers each branch, and each
/// call is appended to `FAKE_GH_LOG` so a test can assert what was asked.
const _fakeGh = r'''#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$FAKE_GH_LOG"
case "${1:-} ${2:-}" in
    'run list')
        printf '4242\t%s\tCI Gate\tfeat/issue-1\t%s\t2099-01-01T00:00:00Z\n' \
            "${FAKE_GH_RUN_STATUS:-completed}" "${FAKE_GH_RUN_ATTEMPT:-1}"
        exit 0
        ;;
    'run view')
        printf '999\tmutation_gate_shards (4)\n'
        exit 0
        ;;
    'api repos/owner/name/actions/jobs/999/logs')
        printf '%s\n' "${FAKE_GH_LOG_TAIL:-}"
        exit 0
        ;;
    'run rerun')
        exit 0
        ;;
esac
exit 0
''';
