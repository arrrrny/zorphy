import 'dart:io';

import 'package:test/test.dart';

/// `scripts/ci_queue_janitor.sh` and the workflow that calls it.
///
/// The adapter hands its whole job to `zuraffa_ci`, so what it can get wrong is
/// everything around that hand-off: which engine version is reused, how long
/// the call may run, and what the job reports when the engine stops early
/// (review findings on #1053, tracked in #1055). Every script case runs the
/// real script against a fake `dart` on PATH, so the decision under test is the
/// script's, not a re-implementation of it.
void main() {
  final repo = Directory.current.parent;
  final script = File('${repo.path}/scripts/ci_queue_janitor.sh');
  final workflow = File('${repo.path}/.github/workflows/ci-queue-janitor.yml');

  late Directory tmp;
  late File dartLog;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ci_queue_janitor_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/ci_queue_janitor.sh');
    dartLog = File('${tmp.path}/dart.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
if [ "$1" = pub ] && [ "$2" = global ] && [ "$3" = list ]; then
  printf '%s\n' "${FAKE_ACTIVATED:-}"
  exit 0
fi
case " $* " in
  *" janitor --help "*)
    if [ "${FAKE_ENGINE_SUPPORTS_MAX_AGE:-0}" = 1 ]; then
      echo "    --max-age-hours  Cancel active runs older than this many hours (0 disables)."
    fi
    exit 0 ;;
esac
if { [ "$1" = pub ] && [ "$2" = global ] && [ "$3" = run ]; } || [ "$1" = run ]; then
  sleep "${FAKE_ENGINE_SLEEP:-0}"
  exit "${FAKE_ENGINE_EXIT:-0}"
fi
exit 0
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Runs the adapter with a fake engine. [activated] is what
  /// `dart pub global list` reports (`zuraffa_ci <version>`, or empty).
  ProcessResult run({
    String pin = '^0.4.0',
    String activated = '',
    String engineExit = '0',
    String engineSleep = '0',
    String timeoutSeconds = '600',
    String supportsMaxAge = '0',
    List<String> args = const ['--repo', 'arrrrny/zorphy'],
  }) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/ci_queue_janitor.sh', ...args],
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'FAKE_ACTIVATED': activated,
        'FAKE_ENGINE_EXIT': engineExit,
        'FAKE_ENGINE_SLEEP': engineSleep,
        'FAKE_ENGINE_SUPPORTS_MAX_AGE': supportsMaxAge,
        'ZURAFFA_CI_VERSION': pin,
        'ZURAFFA_CI_PACKAGE': '',
        'JANITOR_TIMEOUT_SECONDS': timeoutSeconds,
        'HOME': tmp.path,
      },
    );
  }

  group(
    'the activated engine is checked against the pin, not merely reused',
    () {
      // pin, activated, re-activates?
      final cases = <(String, String, bool)>[
        ('^0.4.0', '0.4.0', false),
        ('^0.4.0', '0.4.9', false),
        // Another script (scripts/local_ci.sh) can leave an older engine
        // activated; reusing it would run a janitor that predates the adapter.
        ('^0.4.0', '0.3.0', true),
        // The caret's upper bound is exclusive: ^0.4.0 is < 0.5.0.
        ('^0.4.0', '0.5.0', true),
        ('^0.4.0', '', true),
        ('^0.5.0', '0.5.0', false),
        ('^0.5.0', '0.4.9', true),
      ];
      for (final (pin, activated, reactivates) in cases) {
        test(
          '$pin with ${activated.isEmpty ? 'nothing' : activated} activated',
          () {
            final result = run(
              pin: pin,
              activated: activated.isEmpty ? '' : 'zuraffa_ci $activated',
            );

            expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
            final calls = dartLog.readAsLinesSync();
            expect(calls.first, 'pub global list');
            final activations = calls
                .where((call) => call.startsWith('pub global activate'))
                .toList();
            expect(
              activations,
              reactivates ? ['pub global activate zuraffa_ci $pin'] : isEmpty,
            );
            expect(calls.last, startsWith('pub global run zuraffa_ci:zci '));
          },
        );
      }
    },
  );

  group('the engine call is bounded end to end', () {
    // zuraffa_ci's 60-second HTTP timeout covers `client.send`, not reading the
    // response body: a stalled body has no remaining deadline of its own.
    final hasTimeout =
        Process.runSync('bash', [
          '-c',
          'command -v timeout >/dev/null 2>&1',
        ]).exitCode ==
        0;

    test('a stalled engine is killed at JANITOR_TIMEOUT_SECONDS', () {
      final result = run(timeoutSeconds: '1', engineSleep: '5');

      expect(result.exitCode, 124, reason: 'stderr: ${result.stderr}');
      expect(result.stderr, contains('exceeded 1s'));
    }, skip: hasTimeout ? false : 'timeout(1) is not available on this host');
  });

  group('the rate-floor ending stays green without lying', () {
    test('exit 3 reports a stop, not "nothing happened"', () {
      final result = run(engineExit: '3');

      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      final out = result.stdout.toString();
      expect(out, contains('rate floor'));
      // Cancellations and deletions can already have happened before the
      // floor stopped the pass; the engine's summary is the record of them.
      expect(out, contains('mutation summary'));
      expect(out, isNot(contains('nothing was cancelled or deleted')));
    });
  });

  group('.github/workflows/ci-queue-janitor.yml', () {
    test('installs Dart before invoking the adapter', () {
      final text = workflow.readAsStringSync();
      final setup = text.indexOf('dart-lang/setup-dart');
      final invoke = text.indexOf('bash scripts/ci_queue_janitor.sh');

      expect(
        setup,
        isNot(-1),
        reason:
            'the job runs a Dart package (zuraffa_ci); the runner has no '
            'Dart without this step',
      );
      expect(invoke, isNot(-1));
      expect(setup, lessThan(invoke));
    });

    test('the max_age_hours input defaults to 24 hours and is wired', () {
      final lines = workflow.readAsLinesSync();
      final start = lines.indexWhere(
        (l) => l.trim().startsWith('max_age_hours:'),
      );
      expect(start, isNot(-1));
      final description = lines
          .skip(start + 1)
          .firstWhere(
            (l) => l.trim().startsWith('description:'),
            orElse: () => '',
          );
      final defaultLine = lines
          .skip(start + 1)
          .firstWhere((l) => l.trim().startsWith('default:'), orElse: () => '');

      expect(description, contains('Cancel active runs older than'));
      expect(defaultLine, contains("'24'"));
      expect(
        lines.where((l) => l.contains('MAX_AGE_HOURS:')),
        contains(contains("|| '24'")),
      );
    });

    test(
      '--max-age-hours is forwarded only when the engine knows the flag',
      () {
        final supported = run(
          supportsMaxAge: '1',
          args: const ['--repo', 'arrrrny/zorphy', '--max-age-hours', '24'],
        );
        expect(supported.exitCode, 0, reason: '${supported.stderr}');
        expect(dartLog.readAsLinesSync().last, contains('--max-age-hours 24'));

        final unsupported = run(
          args: const ['--repo', 'arrrrny/zorphy', '--max-age-hours', '24'],
        );
        expect(unsupported.exitCode, 0, reason: '${unsupported.stderr}');
        expect(
          unsupported.stderr,
          contains('does not support --max-age-hours'),
        );
        expect(
          dartLog.readAsLinesSync().last,
          isNot(contains('--max-age-hours')),
        );
      },
    );

    test('--owner without --repo cleans every repo the owner owns', () {
      final result = run(args: const ['--owner', 'arrrrny']);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final call = dartLog.readAsLinesSync().last;
      expect(call, contains('janitor --owner arrrrny '));
      expect(call, isNot(contains('--repos')));
    });
  });
}
