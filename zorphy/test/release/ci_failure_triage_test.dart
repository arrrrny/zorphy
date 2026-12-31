import 'dart:io';

import 'package:test/test.dart';

/// `scripts/ci_failure_triage.sh` — the hourly CI self-heal step.
///
/// It files one issue per distinct failure and closes it when the same
/// workflow/branch goes green. What is testable without a network is its contract
/// with the workflow that calls it: a missing repository or an unknown argument
/// must fail closed (exit 2) rather than silently "find nothing" and report a
/// healthy fleet. The filing logic itself is exercised against a real repository
/// by `workflow_dispatch` with `dry_run: true`.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/ci_failure_triage.sh',
  );

  group('ci_failure_triage.sh usage contract', () {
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

    test('every invocation shape the workflow uses is accepted', () {
      // Hermetic (#1597): drive the triage with a stub `gh` on PATH instead of
      // skipping when the real client is absent — the triage logic is fully
      // testable offline, and a silent skip is the anti-mask defect. The stub
      // logs every invocation, so the run also proves it was served by the stub
      // and did not fall back to a missing real gh.
      final hermeticBin = Directory.systemTemp.createTempSync(
        'ci-triage-hermetic-gh',
      );
      addTearDown(() {
        if (hermeticBin.existsSync()) hermeticBin.deleteSync(recursive: true);
      });
      final ghShim = File('${hermeticBin.path}/gh')..writeAsStringSync(_fakeGh);
      Process.runSync('chmod', ['+x', ghShim.path]);
      final ghLog = File('${hermeticBin.path}/gh.log')..writeAsStringSync('');

      // Parsed only: `--dry-run` keeps it from reading a repository at all, so
      // this asserts the flag set rather than a live call. A regression here is
      // a workflow that fails at 23:00 every hour.
      final result = Process.runSync(
        'bash',
        [
          script.path,
          '--repo',
          'owner/name',
          '--since-hours',
          '24',
          '--max-issues',
          '3',
          '--dry-run',
        ],
        environment: {
          'PATH': '${hermeticBin.path}:${Platform.environment['PATH']}',
          'FAKE_GH_LOG': ghLog.path,
          'GITHUB_REPOSITORY': '',
        },
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        result.stderr as String,
        isNot(contains('unknown argument')),
        reason: 'the workflow passes exactly this shape',
      );
      expect(
        ghLog.readAsLinesSync(),
        isNotEmpty,
        reason: 'expected the stub gh on PATH to serve the triage run',
      );
    });
  });

  // A recovered failure closes its own issue — that half of the contract had no
  // test, and a query `gh` could not even parse left it silently dead: the
  // sub-shell discards stderr (`2>/dev/null`) and its exit status (`|| true`),
  // so an unanswerable query reads exactly like "not green yet".
  group('ci_failure_triage.sh close query', () {
    late Directory bin;
    late File ghLog;

    setUp(() {
      bin = Directory.systemTemp.createTempSync('ci-triage-gh-839');
      ghLog = File('${bin.path}/gh.log')..writeAsStringSync('');
      final shim = File('${bin.path}/gh')..writeAsStringSync(_fakeGh);
      Process.runSync('chmod', ['+x', shim.path]);
    });

    tearDown(() {
      if (bin.existsSync()) bin.deleteSync(recursive: true);
    });

    ProcessResult runTriage({String? greenRuns}) => Process.runSync(
      'bash',
      [script.path, '--repo', 'owner/name'],
      environment: {
        'PATH': '${bin.path}:${Platform.environment['PATH']}',
        'FAKE_GH_LOG': ghLog.path,
        'GITHUB_REPOSITORY': '',
        'FAKE_GH_SUCCESS_RUNS': ?greenRuns,
      },
    );

    test('the green-run query hands gh the arguments gh accepts', () {
      final result = runTriage();
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');

      final greenQuery = ghLog
          .readAsLinesSync()
          .where((line) => line.contains('--workflow ci.yaml'))
          .toList();
      expect(
        greenQuery,
        hasLength(1),
        reason: 'the recovered-issue query runs once per owned issue',
      );
      expect(
        greenQuery.single,
        isNot(contains('--jq --arg')),
        reason:
            '`gh run list` binds no jq variable: `--jq --arg at <at> <program>` '
            'answers `unknown command "at" for "gh run list"` (gh 2.97.0) and '
            'returns no runs at all',
      );
    });

    test('a recovered failure closes its issue at the first green run', () {
      final result = runTriage();
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');

      final closes = ghLog
          .readAsLinesSync()
          .where((line) => line.startsWith('issue close 7 '))
          .toList();
      expect(
        closes,
        hasLength(1),
        reason: 'the issue whose workflow is green again closes itself',
      );
      expect(
        closes.single,
        contains('run/new'),
        reason: 'the green evidence is the run AFTER the failure',
      );
      expect(
        closes.single,
        isNot(contains('run/old')),
        reason: 'a run older than the failure is not recovery evidence',
      );
    });

    test('a green run older than the failure closes nothing', () {
      final result = runTriage(
        greenRuns: '[{"createdAt":"2026-11-30T00:00:00Z","url":"https://github.example/run/old"}]',
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        ghLog.readAsLinesSync().where((line) => line.startsWith('issue close')),
        isEmpty,
        reason: 'the workflow has not been green since the issue was filed',
      );
    });

    test(
      'an unparseable green-run answer closes nothing and does not abort',
      () {
        final result = runTriage(greenRuns: 'not json');
        expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
        expect(
          ghLog.readAsLinesSync().where(
            (line) => line.startsWith('issue close'),
          ),
          isEmpty,
          reason: 'a query that cannot be read is not recovery evidence',
        );
      },
    );
  });
}

/// A stand-in for `gh`: it answers the three queries the triage makes, and it
/// rejects what the real client rejects — `gh run list` takes **no positional
/// argument**, so `--jq --arg at <at> <program>` fails with
/// `unknown command "at" for "gh run list"` (measured against gh 2.97.0)
/// rather than returning runs. Every call is appended to `$FAKE_GH_LOG` first,
/// so the assertions can read the argument shape as well as the outcome.
const _fakeGh = r'''
#!/usr/bin/env bash
set -uo pipefail
printf '%s\n' "$*" >> "$FAKE_GH_LOG"
case "${1:-} ${2:-}" in
    'label create') exit 0 ;;
    'issue close') exit 0 ;;
    'issue list')
        # The one open issue this script owns: filed for `ci.yaml` on `master`
        # at 2026-12-01. `--jq '.[] | "\(.number)\t\(.body)"'` is what the
        # script asks for, so answer in exactly that shape.
        printf '7\t<!-- ci-triage key=abc123 workflow=ci.yaml branch=master run=42 at=2026-12-01T00:00:00Z -->\n'
        exit 0
        ;;
    'run list')
        shift 2
        status=''
        while [ $# -gt 0 ]; do
            case "$1" in
                --repo|--status|--workflow|--branch|--json|--jq|--limit|--created)
                    [ -n "${2:-}" ] || { echo "flag needs an argument: $1" >&2; exit 1; }
                    [ "$1" = '--status' ] && status="$2"
                    shift 2
                    ;;
                *)
                    # The real client's answer to a stray positional.
                    echo "unknown command \"$1\" for \"gh run list\"" >&2
                    exit 1
                    ;;
            esac
        done
        if [ "$status" = 'success' ]; then
            # A green run from BEFORE the failure, and the one after it.
            # `FAKE_GH_SUCCESS_RUNS` overrides the list for the stale-only case.
            if [ -n "${FAKE_GH_SUCCESS_RUNS:-}" ]; then
                printf '%s\n' "$FAKE_GH_SUCCESS_RUNS"
            else
                printf '%s\n' '[{"createdAt":"2026-11-30T00:00:00Z","url":"https://github.example/run/old"},{"createdAt":"2026-12-02T00:00:00Z","url":"https://github.example/run/new"}]'
            fi
        else
            printf '%s\n' '[]'
        fi
        exit 0
        ;;
esac
exit 0
''';
