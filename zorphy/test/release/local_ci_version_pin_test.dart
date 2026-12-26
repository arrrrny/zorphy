import 'dart:io';

import 'package:test/test.dart';

/// `scripts/local_ci.sh` - the `ZURAFFA_CI_VERSION` pin, enforced through the
/// canonical `scripts/zci_engine.sh` guard (issue #1349).
///
/// The adapter no longer hand-rolls a caret parser: it sources the canonical
/// guard shipped by `zuraffa_ci` and calls `zci_engine_guard || exit 2`. The
/// guard asks the engine itself (`zci version --satisfies <pin>`), activates
/// the pin when the activated engine does not satisfy it, and fails closed
/// when the activation does not produce a satisfying engine. The default pin
/// is `^1.5.7`.
///
/// Every case runs the real script against a fake `dart` on PATH, so the
/// decision under test is the script's, not a re-implementation of it.
void main() {
  final scripts = Directory('${Directory.current.parent.path}/scripts');

  late Directory tmp;
  late File dartLog;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local_ci_version_pin_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/state').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    File('${scripts.path}/local_ci.sh')
        .copySync('${tmp.path}/repo/scripts/local_ci.sh');
    File('${scripts.path}/zci_engine.sh')
        .copySync('${tmp.path}/repo/scripts/zci_engine.sh');
    dartLog = File('${tmp.path}/dart.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
case "$*" in
  "pub global list")
    printf '%s\n' "${FAKE_ACTIVATED:-}"
    exit 0 ;;
  "pub global run zuraffa_ci:zci version --satisfies "*)
    if [ -f "$DART_STATE_DIR/activated" ]; then
      exit "${FAKE_SATISFIES_AFTER:-0}"
    fi
    exit "${FAKE_SATISFIES:-0}" ;;
  "pub global activate "*)
    if [ "${FAKE_ACTIVATE_CODE:-0}" -eq 0 ]; then
      : > "$DART_STATE_DIR/activated"
    fi
    exit "${FAKE_ACTIVATE_CODE:-0}" ;;
esac
exit 0
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Runs the adapter in the fake environment. An empty [pin] is handed as an
  /// empty `ZURAFFA_CI_VERSION`, which the adapter treats as unset.
  ProcessResult run({
    String pin = '',
    String activated = '',
    String package = '',
    String satisfies = '0',
    String satisfiesAfter = '0',
    String activateCode = '0',
  }) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/local_ci.sh', '--plan'],
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'DART_STATE_DIR': '${tmp.path}/state',
        'FAKE_ACTIVATED': activated,
        'FAKE_SATISFIES': satisfies,
        'FAKE_SATISFIES_AFTER': satisfiesAfter,
        'FAKE_ACTIVATE_CODE': activateCode,
        'ZURAFFA_CI_VERSION': pin,
        'ZURAFFA_CI_PACKAGE': package,
        'HOME': tmp.path,
      },
    );
  }

  test('the canonical guard ships beside the adapter and is executable', () {
    final engine = File('${scripts.path}/zci_engine.sh');
    expect(engine.existsSync(), isTrue);
    final source = engine.readAsStringSync();
    expect(source, contains('zci_engine_guard()'));
    expect(source, contains('version --satisfies'));
    expect(
      engine.statSync().mode & 0x49,
      isNot(0),
      reason: 'scripts/zci_engine.sh must be executable',
    );
  });

  test('the default pin is ^1.5.7 and a satisfying engine runs the gate', () {
    final result = run();

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    final calls = dartLog.readAsLinesSync();
    expect(
      calls,
      contains('pub global run zuraffa_ci:zci version --satisfies ^1.5.7'),
    );
    expect(
      calls.where((call) => call.startsWith('pub global activate')),
      isEmpty,
    );
    expect(calls.last, startsWith('pub global run zuraffa_ci:local_ci '));
  });

  test('an explicit ZURAFFA_CI_VERSION is handed to the guard verbatim', () {
    final result = run(pin: '^1.4.0');

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    expect(
      dartLog.readAsLinesSync(),
      contains('pub global run zuraffa_ci:zci version --satisfies ^1.4.0'),
    );
  });

  test('a stale engine is activated to the pin, then the gate runs', () {
    final result = run(
      activated: 'zuraffa_ci 1.5.1',
      satisfies: '1',
      satisfiesAfter: '0',
    );

    expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
    final calls = dartLog.readAsLinesSync();
    expect(calls, contains('pub global list'));
    expect(calls, contains('pub global activate zuraffa_ci ^1.5.7'));
    expect(calls.last, startsWith('pub global run zuraffa_ci:local_ci '));
    expect(result.stderr, contains('^1.5.7'));
  });

  test(
    'an engine that still does not satisfy the pin fails closed (exit 2)',
    () {
      final result = run(
        activated: 'zuraffa_ci 1.5.1',
        satisfies: '1',
        satisfiesAfter: '1',
      );

      expect(result.exitCode, 2, reason: 'stderr: ${result.stderr}');
      expect(
        dartLog.readAsLinesSync().where((call) {
          return call.contains('zuraffa_ci:local_ci');
        }),
        isEmpty,
        reason: 'the gate must not run behind an unsatisfying engine',
      );
      expect(result.stderr, contains('^1.5.7'));
    },
  );

  test('a failed activation fails closed (exit 2)', () {
    final result = run(
      activated: 'zuraffa_ci 1.5.1',
      satisfies: '1',
      activateCode: '1',
    );

    expect(result.exitCode, 2, reason: 'stderr: ${result.stderr}');
    expect(
      dartLog.readAsLinesSync().where((call) {
        return call.contains('zuraffa_ci:local_ci');
      }),
      isEmpty,
    );
  });

  group('a local checkout does not read the pin', () {
    test('ZURAFFA_CI_PACKAGE bypasses the guard and runs the checkout', () {
      final package = Directory('${tmp.path}/zuraffa_ci')..createSync();
      File('${package.path}/pubspec.yaml')
          .writeAsStringSync('name: zuraffa_ci\n');

      final result = run(pin: '>=0.2.0', package: package.path);

      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      final calls = dartLog.readAsLinesSync();
      expect(calls.any((call) => call.startsWith('pub global')), isFalse);
      expect(calls.last, startsWith('run zuraffa_ci:local_ci '));
    });
  });
}
