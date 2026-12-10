import 'dart:io';

import 'package:test/test.dart';

/// `scripts/local_ci.sh` - the `ZURAFFA_CI_VERSION` pin.
///
/// The pin is handed verbatim to `dart pub global activate`, which accepts the
/// whole pub constraint grammar, but the script's own `satisfies()` parser
/// judges a caret pin (`^X.Y.Z`) only. A non-caret value used to reach that
/// parser's arithmetic: bash printed `integer expression expected` and
/// `syntax error: operand expected`, the error aborted the enclosing `if`, and
/// neither the activation nor the run branch executed - a stale activation was
/// kept even when it did not satisfy the pin (#921).
///
/// Every case runs the real script against a fake `dart` on PATH, so the
/// decision under test is the script's, not a re-implementation of it.
void main() {
  final script = File('${Directory.current.parent.path}/scripts/local_ci.sh');

  late Directory tmp;
  late File dartLog;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('local_ci_version_pin_');
    Directory('${tmp.path}/bin').createSync();
    Directory('${tmp.path}/repo/scripts').createSync(recursive: true);
    script.copySync('${tmp.path}/repo/scripts/local_ci.sh');
    dartLog = File('${tmp.path}/dart.log');
    final dart = File('${tmp.path}/bin/dart')
      ..writeAsStringSync(r'''#!/usr/bin/env bash
printf '%s\n' "$*" >> "$DART_LOG"
if [ "$1" = pub ] && [ "$2" = global ] && [ "$3" = list ]; then
  printf '%s\n' "${FAKE_ACTIVATED:-}"
  exit 0
fi
exit 0
''');
    Process.runSync('chmod', ['+x', dart.path]);
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Runs the script in the fake environment; [activated] is what
  /// `dart pub global list` reports (`zuraffa_ci <version>`, or empty), and
  /// [package] is `ZURAFFA_CI_PACKAGE` (a local checkout, when set).
  ProcessResult run({
    required String pin,
    String activated = '',
    String package = '',
  }) {
    return Process.runSync(
      'bash',
      ['${tmp.path}/repo/scripts/local_ci.sh', '--plan'],
      environment: {
        'PATH': '${tmp.path}/bin:${Platform.environment['PATH']}',
        'DART_LOG': dartLog.path,
        'FAKE_ACTIVATED': activated,
        'ZURAFFA_CI_VERSION': pin,
        'ZURAFFA_CI_PACKAGE': package,
        'HOME': tmp.path,
      },
    );
  }

  group('a pin the caret parser cannot judge is rejected, not skipped', () {
    for (final pin in ['>=0.2.0', '0.2.x', 'any', '^0.08.0']) {
      test('ZURAFFA_CI_VERSION=$pin fails closed', () {
        final result = run(pin: pin, activated: 'zuraffa_ci 0.2.0');

        expect(result.exitCode, 2, reason: 'stderr: ${result.stderr}');
        expect(result.stderr, contains('caret pin'));
        expect(result.stderr, contains(pin));
        // The old script printed bash arithmetic errors and then ran anyway.
        expect(result.stderr, isNot(contains('integer expression expected')));
        expect(
          dartLog.existsSync(),
          isFalse,
          reason: 'a rejected pin must not activate or run anything',
        );
      });
    }
  });

  group('a local checkout does not read the pin', () {
    test('a non-caret pin is ignored when ZURAFFA_CI_PACKAGE is set', () {
      final package = Directory('${tmp.path}/zuraffa_ci')..createSync();
      File('${package.path}/pubspec.yaml')
          .writeAsStringSync('name: zuraffa_ci\n');

      final result = run(pin: '>=0.2.0', package: package.path);

      expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
      expect(result.stderr, isNot(contains('caret pin')));
      final calls = dartLog.readAsLinesSync();
      expect(calls.any((call) => call == 'pub global list'), isFalse);
      expect(calls.last, startsWith('run zuraffa_ci:local_ci '));
    });
  });

  group('a caret pin keeps deciding from the activated version', () {
    final cases = <(String, String, bool)>[
      // pin, activated, re-activates?
      ('^0.3.0', '0.3.0', false),
      ('^0.3.0', '0.3.9', false),
      ('^0.3.0', '0.2.9', true),
      ('^0.3.0', '0.4.0', true),
      ('^0.3.0', '', true),
      // ^0.0.3 is the PATCH line (>=0.0.3 <0.0.4), not the 0.x line: pub_semver
      // narrows the upper bound to the patch as soon as minor is 0, so 0.0.9
      // does not satisfy it and the script must re-activate. Keeping a stale
      // 0.0.9 here would be the very drift the pin exists to prevent.
      ('^0.0.3', '0.0.3', false),
      ('^0.0.3', '0.0.9', true),
      ('^0.0.3', '0.1.0', true),
    ];
    for (final (pin, activated, reactivates) in cases) {
      test(
        '$pin with ${activated.isEmpty ? 'nothing' : activated} activated',
        () {
          final result = run(pin: pin, activated: 'zuraffa_ci $activated');

          expect(result.exitCode, 0, reason: 'stderr: ${result.stderr}');
          expect(result.stderr, isNot(contains('integer expression expected')));
          final calls = dartLog.readAsLinesSync();
          expect(calls.first, 'pub global list');
          final activations = calls
              .where((call) => call.startsWith('pub global activate'))
              .toList();
          expect(
            activations,
            reactivates ? ['pub global activate zuraffa_ci $pin'] : isEmpty,
          );
          expect(calls.last, startsWith('pub global run zuraffa_ci:local_ci '));
        },
      );
    }
  });
}
