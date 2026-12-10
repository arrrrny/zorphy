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
      final result = Process.runSync('bash', [script.path, '--repo', 'zorphy']);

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
      final chmod = Process.runSync('chmod', ['+x', shim.path]);
      // A non-executable fake gh is worse than no fake at all: the helper
      // keeps the host PATH, so bash would fall through to the real `gh`.
      if (chmod.exitCode != 0) {
        fail(
          'chmod +x ${shim.path} failed (${chmod.exitCode}): ${chmod.stderr}',
        );
      }
    });

    tearDown(() {
      if (bin.existsSync()) bin.deleteSync(recursive: true);
    });

    ProcessResult run({
      required String logTail,
      String runStatus = 'completed',
      String attempt = '1',
      String sinceHours = '24',
      String runConclusion = 'failure',
      String jobConclusion = 'failure',
      String createdAt = '2099-01-01T00:00:00Z',
      bool failRunList = false,
      bool failRunView = false,
      bool failRerun = false,
      String failJobLog = '',
      bool dryRun = true,
    }) => Process.runSync(
      'bash',
      [
        script.path,
        '--repo',
        'owner/name',
        '--since-hours',
        sinceHours,
        if (dryRun) '--dry-run',
      ],
      environment: {
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'FAKE_GH_LOG': ghLog.path,
        'FAKE_GH_LOG_TAIL': logTail,
        'FAKE_GH_RUN_STATUS': runStatus,
        'FAKE_GH_RUN_ATTEMPT': attempt,
        'FAKE_GH_RUN_CONCLUSION': runConclusion,
        'FAKE_GH_JOB_CONCLUSION': jobConclusion,
        'FAKE_GH_RUN_CREATED_AT': createdAt,
        'FAKE_GH_RUN_LIST_FAILS': failRunList ? '1' : '0',
        'FAKE_GH_RUN_VIEW_FAILS': failRunView ? '1' : '0',
        'FAKE_GH_RERUN_FAILS': failRerun ? '1' : '0',
        'FAKE_GH_JOB_LOG_FAILS': failJobLog,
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

    test('a shutdown that concludes cancelled is re-run too', () {
      // A lost runner concludes the run and its jobs `cancelled`, not
      // `failure`; the shutdown log is the evidence, the conclusion is not.
      final result = run(
        logTail:
            '##[error]Process completed with exit code 143.\n'
            '##[error]The runner has received a shutdown signal.',
        runConclusion: 'cancelled',
        jobConclusion: 'cancelled',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        result.stdout as String,
        contains('would re-run CI Gate / mutation_gate_shards (4)'),
      );
    });

    test(
      'an ordinary cancellation without a shutdown marker is left alone',
      () {
        final result = run(
          logTail: '##[error]The operation was canceled.',
          runConclusion: 'cancelled',
          jobConclusion: 'cancelled',
        );

        expect(result.exitCode, 0);
        expect(result.stdout as String, isNot(contains('would re-run')));
      },
    );

    test('a run older than the window is not inspected', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        createdAt: '2000-01-01T00:00:00Z',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('inspected 0 failed run(s)'));
      expect(result.stdout as String, isNot(contains('would re-run')));
      expect(
        ghCalls().join('\n'),
        contains('--created >='),
        reason: 'the window belongs on the server-side run list',
      );
    });

    test(
      'a failing gh run list fails the step instead of reading as empty',
      () {
        final result = run(
          logTail: '##[error]The runner has received a shutdown signal.',
          failRunList: true,
        );

        expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
        expect(result.stderr as String, contains('gh run list failed'));
        expect(result.stdout as String, isNot(contains('no failed runs')));
      },
    );

    test('a failing gh run view fails the step instead of reading as done', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        failRunView: true,
      );

      expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
      expect(result.stderr as String, contains('could not read the job list'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a zero-padded --since-hours is decimal, not octal', () {
      // Bash reads 08 as an octal literal: the cutoff arithmetic used to die
      // "value too great for base" before any run was inspected.
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        sinceHours: '08',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('inspected 1 failed run(s)'));
    });

    test(
      'a rate-limited job log fails the step instead of reading as real',
      () {
        // A 403 carries no marker, so silence used to look exactly like a red
        // with no infrastructure marker: a 126-run pass then answered
        // "0 re-run(s)" while every shutdown it inspected was unreadable.
        final result = run(
          logTail: 'unused',
          failJobLog: 'gh: API rate limit exceeded for user ID 42 (HTTP 403)',
        );

        expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
        expect(result.stderr as String, contains('rate-limited'));
        expect(result.stdout as String, isNot(contains('would re-run')));
      },
    );

    test('an unreadable job log fails the step too', () {
      final result = run(
        logTail: 'unused',
        failJobLog: 'gh: Not Found (HTTP 404)',
      );

      expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
      expect(result.stderr as String, contains('could not read the log'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('a log that no longer exists is counted, not fatal', () {
      // Run 48605180365: 1,254 job logs answered `BlobNotFound` — expired
      // blobs and cancelled jobs that never wrote one — and the pass exited 2,
      // so the one job that heals CIs was itself a permanent red. A log that
      // does not exist cannot be judged by any later pass either, so it is a
      // fact about retention, counted and named, not a failure.
      final result = run(
        logTail: 'unused',
        failJobLog:
            '<?xml version="1.0" encoding="utf-8"?><Error><Code>BlobNotFound'
            '</Code><Message>The specified blob does not exist.</Message>'
            '</Error>',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        result.stdout as String,
        contains('1 with no log left to read'),
        reason: 'the pass must say what it could not judge:\n${result.stdout}',
      );
      expect(
        result.stdout as String,
        isNot(contains('would re-run')),
        reason: 'an unjudgeable log is not a re-run',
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

    test('a verdict outside the 20k tail still keeps the shard red', () {
      // The shard summary is uncapped: a large survivor list can push the
      // verdict line out of the 20000-byte tail while the shutdown marker
      // stays at the very end. Judging only the tail would re-roll survivors.
      final filler = 'x' * 21000;
      final result = run(
        logTail:
            'FAIL — 12 mutant(s) of 231 NOT killed\n$filler\n'
            '##[error]The runner has received a shutdown signal.',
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
      expect(
        ghCalls(),
        contains('api repos/owner/name/actions/jobs/999/logs'),
        reason: 'the cap cannot be judged without reading the log',
      );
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

    test('an in-progress run with a dead shard is counted, not dropped', () {
      // A run reports no conclusion until every job settles, so a shard that
      // died while a sibling was still sweeping hides behind a null
      // conclusion. The census must see it — the deferral below, not the run
      // list, is where "only a complete run can be re-run" belongs.
      final result = run(
        logTail:
            '##[error]Process completed with exit code 143.\n'
            '##[error]The runner has received a shutdown signal.',
        runStatus: 'in_progress',
        runConclusion: 'none',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('inspected 1 failed run(s)'));
      expect(result.stdout as String, contains('defer'));
      expect(result.stdout as String, isNot(contains('would re-run')));
    });

    test('an unfinished run is counted when gh exports "" as its conclusion', () {
      // `gh run list --json conclusion` exports an unfinished run as the empty
      // string, not null; a census selecting only null never sees the shard.
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        runStatus: 'in_progress',
        runConclusion: 'empty',
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout as String, contains('inspected 1 failed run(s)'));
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

    test('a refused re-run fails the pass instead of reporting success', () {
      final result = run(
        logTail: '##[error]The runner has received a shutdown signal.',
        dryRun: false,
        failRerun: true,
      );

      expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
      expect(result.stderr as String, contains('gh refused'));
      expect(result.stderr as String, contains('were refused by gh'));
    });
  });
}

/// A `gh` that answers the three calls this script makes.
///
/// The script reads `run list`, `run view --json jobs` and the job log through
/// `api`, then optionally calls `run rerun`. The first two are answered the way
/// `gh` answers them: a JSON document piped through the real `jq` with the
/// script's own `--jq` expression, so the selectors (failed/cancelled runs and
/// jobs, the attempt and window fields) execute for real instead of being
/// pre-filtered by the shim. Every answer is steerable through the environment
/// so one shim covers each branch, and each call is appended to `FAKE_GH_LOG`
/// so a test can assert what was asked.
const _fakeGh = r'''#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$FAKE_GH_LOG"

jq_expr=""
prev=""
for arg in "$@"; do
    if [ "$prev" = "--jq" ]; then jq_expr="$arg"; fi
    prev="$arg"
done

case "${1:-} ${2:-}" in
    'run list')
        if [ "${FAKE_GH_RUN_LIST_FAILS:-0}" = "1" ]; then
            echo 'gh: Not Found (HTTP 404)' >&2
            exit 1
        fi
        runs_json="$(jq -n \
            --argjson id 4242 \
            --arg status "${FAKE_GH_RUN_STATUS:-completed}" \
            --arg conclusion "${FAKE_GH_RUN_CONCLUSION:-failure}" \
            --arg workflow "CI Gate" \
            --arg branch "feat/issue-1" \
            --arg created "${FAKE_GH_RUN_CREATED_AT:-2099-01-01T00:00:00Z}" \
            --argjson attempt "${FAKE_GH_RUN_ATTEMPT:-1}" \
            '[{databaseId: $id, status: $status,
               conclusion: (if $conclusion == "none" then null
                            elif $conclusion == "empty" then ""
                            else $conclusion end),
               workflowName: $workflow, headBranch: $branch,
               createdAt: $created, attempt: $attempt}]')"
        if [ -n "$jq_expr" ]; then
            printf '%s' "$runs_json" | jq -r "$jq_expr"
        else
            printf '%s\n' "$runs_json"
        fi
        exit 0
        ;;
    'run view')
        if [ "${FAKE_GH_RUN_VIEW_FAILS:-0}" = "1" ]; then
            echo 'gh: Not Found (HTTP 404)' >&2
            exit 1
        fi
        jobs_json="$(jq -n \
            --argjson id 999 \
            --arg name "mutation_gate_shards (4)" \
            --arg conclusion "${FAKE_GH_JOB_CONCLUSION:-failure}" \
            '{jobs: [{databaseId: $id, name: $name, conclusion: $conclusion}]}')"
        if [ -n "$jq_expr" ]; then
            printf '%s' "$jobs_json" | jq -r "$jq_expr"
        else
            printf '%s\n' "$jobs_json"
        fi
        exit 0
        ;;
    'api repos/owner/name/actions/jobs/999/logs')
        if [ -n "${FAKE_GH_JOB_LOG_FAILS:-}" ]; then
            printf '%s\n' "$FAKE_GH_JOB_LOG_FAILS" >&2
            exit 1
        fi
        printf '%s\n' "${FAKE_GH_LOG_TAIL:-}"
        exit 0
        ;;
    'run rerun')
        if [ "${FAKE_GH_RERUN_FAILS:-0}" = "1" ]; then
            echo 'gh: HTTP 403: Resource not accessible by integration' >&2
            exit 1
        fi
        exit 0
        ;;
esac
exit 0
''';
