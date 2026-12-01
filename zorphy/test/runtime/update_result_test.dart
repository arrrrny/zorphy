// Mutation-coverage suite for the CLI self-update result models (specs/440
// row 60): exact-string toString pins for both check and perform results.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/update_result.dart';

void main() {
  group('UpdateCheckResult.toString', () {
    test('unknown latest falls back and shows the message', () {
      const r = UpdateCheckResult(
        currentVersion: '1.0.0',
        updateAvailable: false,
        message: 'boom',
      );
      expect(r.toString(), 'Could not determine latest version.\nboom\n');
    });

    test('unknown latest without message is a single line', () {
      const r = UpdateCheckResult(
        currentVersion: '1.0.0',
        updateAvailable: false,
        message: '',
      );
      expect(r.toString(), 'Could not determine latest version.\n');
    });

    test('update available branch suppresses the message', () {
      const r = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '2.0.0',
        updateAvailable: true,
        message: 'ignored when latest known',
      );
      expect(
        r.toString(),
        'Current version:  1.0.0\n'
        'Latest version:   2.0.0\n'
        '\n'
        'A newer version is available!\n',
      );
    });

    test('up-to-date branch suppresses the message', () {
      const r = UpdateCheckResult(
        currentVersion: '1.2.3',
        latestVersion: '1.2.3',
        updateAvailable: false,
        message: 'quiet',
      );
      expect(
        r.toString(),
        'Current version:  1.2.3\n'
        'Latest version:   1.2.3\n'
        '\n'
        'CLI is up to date.\n',
      );
    });
  });

  group('UpdateResult.toString', () {
    test('success with new version omits the failure arms', () {
      const r = UpdateResult(
        success: true,
        message: 'done',
        newVersion: '2.0.0',
        exitCode: 0,
      );
      expect(r.toString(), 'Update successful!\nNew version: 2.0.0\ndone\n');
    });

    test('success without new version', () {
      const r = UpdateResult(success: true, message: 'done');
      expect(r.toString(), 'Update successful!\ndone\n');
    });

    test('failure with exit code', () {
      const r = UpdateResult(success: false, message: 'nope', exitCode: 66);
      expect(r.toString(), 'Update failed.\nExit code: 66\nnope\n');
    });

    test('failure without exit code', () {
      const r = UpdateResult(success: false, message: 'nope');
      expect(r.toString(), 'Update failed.\nnope\n');
    });
  });
}
