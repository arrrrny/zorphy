import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/version_checker.dart';
import 'package:zorphy/src/cli/models/update_result.dart';

void main() {
  VersionChecker build({
    String current = '1.0.0',
    FetchJsonFunction? fetchJson,
    RunProcessFunction? processRunner,
  }) => VersionChecker(
    currentVersion: current,
    fetchJson: fetchJson,
    processRunner: processRunner,
  );

  String pubDevJson(String latest) => jsonEncode({
    'latest': {'version': latest},
  });

  group('checkForUpdateSync', () {
    test('a newer latest reports an update is available', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '2.0.0'},
        },
      );
      expect(r.updateAvailable, isTrue);
      expect(r.latestVersion, '2.0.0');
      expect(r.message, 'Update available: 1.0.0 → 2.0.0');
    });

    test('the same version reports already latest', () {
      final r = build(current: '2.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '2.0.0'},
        },
      );
      expect(r.updateAvailable, isFalse);
      expect(r.message, 'Already on the latest version.');
    });

    test('an unparseable response yields the parse-failure message', () {
      final r = build().checkForUpdateSync(pubDevResponse: {});
      expect(r.updateAvailable, isFalse);
      expect(r.message, 'Could not parse latest version.');
    });

    test('the versions-list fallback selects the highest stable', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '1.0.0'},
            {'version': '3.1.0'},
            {'version': '2.5.0'},
          ],
        },
      );
      expect(r.latestVersion, '3.1.0');
      expect(r.updateAvailable, isTrue);
    });

    test('the fallback prefers stable over prerelease', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '4.0.0-dev.1'},
            {'version': '2.0.0'},
          ],
        },
      );
      expect(r.latestVersion, '2.0.0');
    });

    test('the fallback takes the highest prerelease when no stable exists', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '2.0.0-dev.2'},
            {'version': '2.0.0-dev.10'},
          ],
        },
      );
      expect(r.latestVersion, '2.0.0-dev.10');
    });
  });

  group('version comparison (prerelease tie-breaks)', () {
    test('a stable release beats its own prerelease', () {
      final r = build(current: '3.0.0-dev.8').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '3.0.0'},
        },
      );
      expect(r.updateAvailable, isTrue);
    });

    test('a prerelease does not beat the stable current', () {
      final r = build(current: '3.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '3.0.0-dev.9'},
        },
      );
      expect(r.updateAvailable, isFalse);
    });

    test('prerelease identifiers compare numerically (-10 > -2)', () {
      final r = build(current: '2.0.0-dev.2').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '2.0.0-dev.10'},
        },
      );
      expect(r.updateAvailable, isTrue);
    });

    test('a v-prefixed current version is parsed', () {
      final r = build(current: 'v1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '1.5.0'},
        },
      );
      expect(r.updateAvailable, isTrue);
    });

    test(
      'a non-numeric current prerelease id compares lexically against a numeric latest',
      () {
        // cn == null (current "alpha" is non-numeric), ln != null (latest "2" is numeric)
        // lexical: "2".compareTo("alpha") < 0 → not newer
        final r = build(current: '2.0.0-alpha').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0-2'},
          },
        );
        expect(r.updateAvailable, isFalse);
      },
    );

    test(
      'a numeric current prerelease id compares lexically against a non-numeric latest',
      () {
        // cn != null (current "2" is numeric), ln == null (latest "alpha" is non-numeric)
        // lexical: "alpha".compareTo("2") > 0 → newer
        final r = build(current: '2.0.0-2').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0-alpha'},
          },
        );
        expect(r.updateAvailable, isTrue);
      },
    );
  });

  group('checkForUpdate error handling', () {
    test('a SocketException yields the network message', () async {
      final v = build(
        fetchJson: (_, {Duration? timeout}) async {
          throw const SocketException('down');
        },
      );
      final r = await v.checkForUpdate();
      expect(r.updateAvailable, isFalse);
      expect(r.message, contains('Network error'));
    });

    test('a FormatException yields the parse-failure message', () async {
      final v = build(
        fetchJson: (_, {Duration? timeout}) async {
          throw const FormatException('bad');
        },
      );
      final r = await v.checkForUpdate();
      expect(r.message, contains('Failed to parse pub.dev response'));
    });

    test('a TimeoutException yields the timeout message', () async {
      final v = build(
        fetchJson: (_, {Duration? timeout}) async {
          throw TimeoutException('slow');
        },
      );
      final r = await v.checkForUpdate();
      expect(r.message, contains('Request timed out'));
    });

    test('an unexpected error yields the unexpected message', () async {
      final v = build(
        fetchJson: (_, {Duration? timeout}) async {
          throw StateError('boom');
        },
      );
      final r = await v.checkForUpdate();
      expect(r.message, contains('Unexpected error checking for update'));
    });

    test('a successful fetch reports an available update', () async {
      final v = build(
        current: '1.0.0',
        fetchJson: (_, {Duration? timeout}) async => pubDevJson('2.0.0'),
      );
      final r = await v.checkForUpdate();
      expect(r.updateAvailable, isTrue);
      expect(r.latestVersion, '2.0.0');
    });
  });

  group('performUpdate', () {
    test('a zero exit code is a success', () async {
      final v = build(
        processRunner: (_, __) async => ProcessResult(0, 0, '', ''),
      );
      final r = await v.performUpdate();
      expect(r.success, isTrue);
      expect(r.message, contains('Successfully updated zorphy'));
    });

    test('a non-zero exit code is a failure carrying the code', () async {
      final v = build(
        processRunner: (_, __) async => ProcessResult(0, 3, '', 'nope'),
      );
      final r = await v.performUpdate();
      expect(r.success, isFalse);
      expect(r.exitCode, 3);
      expect(r.message, contains('failed'));
    });

    test('a ProcessException is a failure', () async {
      final v = build(
        processRunner: (_, __) async =>
            throw const ProcessException('dart', ['pub']),
      );
      final r = await v.performUpdate();
      expect(r.success, isFalse);
      expect(r.message, contains('Failed to run update command'));
    });
  });

  group('performUpdateAndVerify', () {
    test('a failed update short-circuits verification', () async {
      final v = build(
        processRunner: (_, __) async => ProcessResult(0, 1, '', 'err'),
      );
      final r = await v.performUpdateAndVerify();
      expect(r.success, isFalse);
    });

    test('a successful verify reports the running version', () async {
      final calls = <List<String>>[];
      final v = build(
        processRunner: (exe, args) async {
          calls.add([exe, ...args]);
          if (exe == 'zorphy_cli') return ProcessResult(0, 0, '9.9.9\n', '');
          return ProcessResult(0, 0, '', '');
        },
      );
      final r = await v.performUpdateAndVerify();
      expect(r.success, isTrue);
      expect(r.newVersion, '9.9.9');
      expect(r.message, contains('Updated and verified'));
    });

    test('a failed verify still reports success with a manual note', () async {
      final v = build(
        processRunner: (exe, args) async {
          if (exe == 'zorphy_cli') return ProcessResult(0, 1, '', '');
          return ProcessResult(0, 0, '', '');
        },
      );
      final r = await v.performUpdateAndVerify();
      expect(r.success, isTrue);
      expect(r.message, contains('version verification failed'));
    });

    test(
      'a verify throw reports success with a could-not-verify note',
      () async {
        final v = build(
          processRunner: (exe, args) async {
            if (exe == 'zorphy_cli') throw StateError('x');
            return ProcessResult(0, 0, '', '');
          },
        );
        final r = await v.performUpdateAndVerify();
        expect(r.success, isTrue);
        expect(r.message, contains('could not verify'));
      },
    );
  });

  group('_extractLatestVersion shape-mismatch branches (L217/234/239)', () {
    test(
      'an empty latest.version string falls through to the versions list',
      () {
        final r = build(current: '1.0.0').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': ''},
            'versions': [
              {'version': '2.0.0'},
            ],
          },
        );
        expect(r.latestVersion, '2.0.0');
      },
    );

    test('a non-string latest.version falls through to the versions list', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': 123},
          'versions': [
            {'version': '3.0.0'},
          ],
        },
      );
      expect(r.latestVersion, '3.0.0');
    });

    test('an empty versions list yields the parse-failure message', () {
      final r = build().checkForUpdateSync(
        pubDevResponse: {'versions': const []},
      );
      expect(r.updateAvailable, isFalse);
      expect(r.message, 'Could not parse latest version.');
    });

    test('versions entries with empty/non-string versions are skipped', () {
      final r = build(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': ''},
            {'version': 42},
            {'version': '2.5.0'},
          ],
        },
      );
      expect(r.latestVersion, '2.5.0');
    });

    test('a versions list with no usable entries yields null', () {
      final r = build().checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': ''},
            {'notversion': 'x'},
          ],
        },
      );
      expect(r.message, 'Could not parse latest version.');
    });
  });

  group(
    '_isNewer unparseable and prerelease-with-build (L297/310/341/352)',
    () {
      test('two identical unparseable versions are not newer', () {
        final r = build(current: 'not-a-version').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': 'not-a-version'},
          },
        );
        expect(r.updateAvailable, isFalse);
      });

      test('two different unparseable versions report newer', () {
        final r = build(current: 'alpha').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': 'beta'},
          },
        );
        expect(r.updateAvailable, isTrue);
      });

      test('equal stable bases report not newer', () {
        final r = build(current: '2.0.0').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0'},
          },
        );
        expect(r.updateAvailable, isFalse);
      });

      test('a prerelease with build metadata is parsed', () {
        final r = build(current: '2.0.0-dev.1').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0-dev.2+build.5'},
          },
        );
        expect(r.updateAvailable, isTrue);
      });

      test('a trailing-dash empty prerelease is treated as stable', () {
        final r = build(current: '2.0.0').checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0-'},
          },
        );
        expect(r.updateAvailable, isFalse);
      });

      test(
        'the versions list prefers stable over prerelease with build tag',
        () {
          final r = build(current: '1.0.0').checkForUpdateSync(
            pubDevResponse: {
              'versions': [
                {'version': '5.0.0-beta+build'},
                {'version': '2.0.0'},
              ],
            },
          );
          expect(r.latestVersion, '2.0.0');
        },
      );
    },
  );
}
