// Paired test for zorphy/lib/src/cli/models/update_result.dart (§3.9).
// UpdateCheckResult / UpdateResult are the self-update command result models;
// their toString renders the outcome per state (no latest version / available
// / up-to-date, and success / failure with exit code). The rendering branches
// are the behavior.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/update_result.dart';

void main() {
  group('UpdateCheckResult.toString', () {
    test('reports that the latest version is unknown when null', () {
      final result = UpdateCheckResult(
        currentVersion: '1.0.0',
        updateAvailable: false,
        message: 'network down',
      );
      expect(
        result.toString(),
        contains('Could not determine latest version.'),
      );
      // the message is surfaced when there is no latest version
      expect(result.toString(), contains('network down'));
    });

    test('announces a newer version when available', () {
      final result = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '2.0.0',
        updateAvailable: true,
        message: '',
      );
      final out = result.toString();
      expect(out, contains('Current version:  1.0.0'));
      expect(out, contains('Latest version:   2.0.0'));
      expect(out, contains('A newer version is available!'));
      expect(out, isNot(contains('CLI is up to date.')));
    });

    test('reports up to date when no newer version exists', () {
      final result = UpdateCheckResult(
        currentVersion: '1.0.0',
        latestVersion: '1.0.0',
        updateAvailable: false,
        message: '',
      );
      expect(result.toString(), contains('CLI is up to date.'));
      expect(
        result.toString(),
        isNot(contains('A newer version is available!')),
      );
    });
  });

  group('UpdateResult.toString', () {
    test('reports success and the new version', () {
      final result = UpdateResult(
        success: true,
        message: 'done',
        newVersion: '2.0.0',
      );
      final out = result.toString();
      expect(out, contains('Update successful!'));
      expect(out, contains('New version: 2.0.0'));
      expect(out, contains('done'));
    });

    test('reports failure with the exit code', () {
      final result = UpdateResult(
        success: false,
        message: 'activate failed',
        exitCode: 1,
      );
      final out = result.toString();
      expect(out, contains('Update failed.'));
      expect(out, contains('Exit code: 1'));
      expect(out, contains('activate failed'));
      expect(out, isNot(contains('Update successful!')));
    });
  });
}
