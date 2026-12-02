import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/update_result.dart';

void main() {
  group('UpdateCheckResult.toString', () {
    test('null latestVersion reports could-not-determine', () {
      final r = UpdateCheckResult(
        currentVersion: '1.0.0',
        updateAvailable: false,
        message: 'network error',
      );
      expect(r.toString(), contains('Could not determine latest version.'));
      expect(r.toString(), contains('network error'));
    });

    test('update available prints both versions and the prompt', () {
      final r = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '1.1.0',
        updateAvailable: true,
        message: '',
      );
      final s = r.toString();
      expect(s, contains('Current version:  1.0.0'));
      expect(s, contains('Latest version:   1.1.0'));
      expect(s, contains('A newer version is available!'));
      // The blank separator line precedes the availability prompt.
      expect(s, contains('Latest version:   1.1.0\n\nA newer version'));
      expect(s, isNot(contains('CLI is up to date.')));
    });

    test('up to date prints the up-to-date branch', () {
      final r = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '1.0.0',
        updateAvailable: false,
        message: '',
      );
      expect(r.toString(), contains('CLI is up to date.'));
      // The blank separator line precedes the up-to-date line.
      expect(r.toString(), contains('Latest version:   1.0.0\n\nCLI is up to date.'));
      expect(r.toString(), isNot(contains('A newer version is available!')));
    });

    test('non-empty message with a known latest is not appended', () {
      final r = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '1.1.0',
        updateAvailable: true,
        message: 'should not appear',
      );
      expect(r.toString(), isNot(contains('should not appear')));
    });

    test('empty message with null latest is not appended', () {
      final r = UpdateCheckResult(
        currentVersion: '1.0.0',
        updateAvailable: false,
        message: '',
      );
      final lines = r.toString().split('\n');
      expect(lines.where((l) => l.contains('message')).isEmpty, isTrue);
    });
  });

  group('UpdateResult.toString', () {
    test('success with newVersion', () {
      final r = UpdateResult(
        success: true,
        message: 'done',
        newVersion: '2.0.0',
      );
      final s = r.toString();
      expect(s, contains('Update successful!'));
      expect(s, contains('New version: 2.0.0'));
      expect(s, contains('done'));
    });

    test('success without newVersion omits the version line', () {
      final r = UpdateResult(success: true, message: 'done');
      expect(r.toString(), isNot(contains('New version:')));
    });

    test('failure with exitCode', () {
      final r = UpdateResult(
        success: false,
        message: 'boom',
        exitCode: 3,
      );
      final s = r.toString();
      expect(s, contains('Update failed.'));
      expect(s, contains('Exit code: 3'));
    });

    test('failure without exitCode omits the exit-code line', () {
      final r = UpdateResult(success: false, message: 'boom');
      expect(r.toString(), isNot(contains('Exit code:')));
    });
  });
}