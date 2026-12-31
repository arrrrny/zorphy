// Paired test for zorphy/lib/src/cli/services/doctor_service.dart (§3.9).
// DoctorService.run: the dry-run vs real split (dry-run reports would-delete
// without deleting/building; real deletes via the injected deleter, runs the
// build runner via the injected runner, then counts and scans for InvalidType),
// and the resulting health. All side effects are injected, so the test drives
// the real control flow with fakes.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/doctor_service.dart';
import 'package:zorphy/src/cli/models/doctor_result.dart';

ProcessResult _processResult(int exitCode) =>
    ProcessResult(0, exitCode, '', '');

void main() {
  group('DoctorService.run dryRun', () {
    test(
      'reports would-delete files but deletes nothing and builds nothing',
      () async {
        var deleteCalls = 0;
        var buildCalls = 0;
        final service = DoctorService(
          projectDir: '/proj',
          findFiles: (projectDir, {List<String> sourceDirs = const []}) =>
              const ['/proj/lib/a.zorphy.dart'],
          deleteFile: (path) {
            deleteCalls++;
            return true;
          },
          processRunner: (executable, args, {workingDirectory}) async {
            buildCalls++;
            return _processResult(0);
          },
          readFile: (path) => '',
        );

        final result = await service.run(dryRun: true);

        expect(result.dryRun, isTrue);
        // the stale generated file is reported as would-be-deleted
        expect(result.deletedFiles, ['/proj/lib/a.zorphy.dart']);
        expect(deleteCalls, 0, reason: 'dryRun must not delete');
        expect(buildCalls, 0, reason: 'dryRun must not run the build');
        expect(result.regeneratedCount, 0);
        expect(result.buildExitCode, isNull);
        expect(result.remainingInvalidTypeFiles, isEmpty);
      },
    );
  });

  group('DoctorService.run real', () {
    test('deletes, rebuilds, and reports healthy when clean', () async {
      final deleted = <String>[];
      final service = DoctorService(
        projectDir: '/proj',
        findFiles: (projectDir, {List<String> sourceDirs = const []}) => const [
          '/proj/lib/a.zorphy.dart',
        ],
        deleteFile: (path) {
          deleted.add(path);
          return true;
        },
        processRunner: (executable, args, {workingDirectory}) async =>
            _processResult(0),
        readFile: (path) => 'clean content',
      );

      final result = await service.run();

      expect(result.dryRun, isFalse);
      expect(result.deletedFiles, ['/proj/lib/a.zorphy.dart']);
      expect(deleted, ['/proj/lib/a.zorphy.dart']);
      expect(result.buildExitCode, 0);
      expect(result.regeneratedCount, 1);
      expect(result.remainingInvalidTypeFiles, isEmpty);
      expect(result.health, DoctorHealth.healthy);
    });

    test(
      'flags InvalidType remnants as warnings after a clean build',
      () async {
        final service = DoctorService(
          projectDir: '/proj',
          findFiles: (projectDir, {List<String> sourceDirs = const []}) =>
              const ['/proj/lib/a.zorphy.dart'],
          deleteFile: (path) => true,
          processRunner: (executable, args, {workingDirectory}) async =>
              _processResult(0),
          readFile: (path) => 'class InvalidType remains {}',
        );

        final result = await service.run();

        expect(result.health, DoctorHealth.warnings);
        expect(result.remainingInvalidTypeFiles, ['/proj/lib/a.zorphy.dart']);
      },
    );

    test('a failing build is unhealthy', () async {
      final service = DoctorService(
        projectDir: '/proj',
        findFiles: (projectDir, {List<String> sourceDirs = const []}) =>
            const [],
        deleteFile: (path) => true,
        processRunner: (executable, args, {workingDirectory}) async =>
            _processResult(1),
        readFile: (path) => '',
      );

      final result = await service.run();

      expect(result.buildExitCode, 1);
      expect(result.health, DoctorHealth.unhealthy);
    });
  });
}
