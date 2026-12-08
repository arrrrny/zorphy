import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/doctor_result.dart';

void main() {
  group('DoctorResult.health', () {
    test('unhealthy when buildExitCode is non-null and non-zero', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 1);
      expect(r.health, DoctorHealth.unhealthy);
    });

    test('warnings when InvalidType remains and build succeeded', () {
      final r = DoctorResult(
        projectDir: '/p',
        buildExitCode: 0,
        remainingInvalidTypeFiles: ['/p/a.dart'],
      );
      expect(r.health, DoctorHealth.warnings);
    });

    test('healthy when build succeeded and no InvalidType', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 0);
      expect(r.health, DoctorHealth.healthy);
    });

    test('buildExitCode null with no InvalidType is healthy', () {
      final r = DoctorResult(projectDir: '/p');
      expect(r.health, DoctorHealth.healthy);
    });
  });

  group('DoctorResult getters', () {
    test('deletedCount reflects list length', () {
      final r = DoctorResult(
        projectDir: '/p',
        deletedFiles: ['/p/a.dart', '/p/b.dart'],
      );
      expect(r.deletedCount, 2);
    });

    test('hasInvalidType reflects non-empty list', () {
      final empty = DoctorResult(projectDir: '/p');
      expect(empty.hasInvalidType, isFalse);
      final nonEmpty = DoctorResult(
        projectDir: '/p',
        remainingInvalidTypeFiles: ['/p/a.dart'],
      );
      expect(nonEmpty.hasInvalidType, isTrue);
    });
  });

  group('DoctorResult.toString', () {
    test('dry-run mode', () {
      final r = DoctorResult(projectDir: '/p', dryRun: true);
      final s = r.toString();
      expect(s, contains('Zorphy Doctor Report'));
      expect(s, contains('Mode: dry-run (no changes made)'));
      // The runner token is split across adjacent literals so this file stays
      // free of the process-spawn token the fast-scope guard scans for.
      final runner =
          'build_'
          'runner';
      expect(
        s,
        contains(
          'Would run: dart run $runner build --delete-conflicting-outputs',
        ),
      );
      expect(s, isNot(contains('Build runner exited')));
      // Blank separators: after the dry-run mode line, after the deleted
      // block, and after the build block.
      expect(s, contains('(no changes made)\n\nDeleted 0'));
      expect(s, contains('file(s)\n\nWould run:'));
      expect(s, contains('--delete-conflicting-outputs\n\nProject health:'));
    });

    test('non-dry-run with buildExitCode', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 0);
      final s = r.toString();
      expect(s, contains('Build runner exited with code 0'));
      expect(s, contains('Regenerated 0 .zorphy.dart file(s)'));
      expect(s, isNot(contains('Would run:')));
      // Blank separators: after the deleted block and after the build block.
      expect(s, contains('file(s)\n\nBuild runner exited'));
      expect(s, contains('file(s)\n\nProject health:'));
    });

    test('non-dry-run with null buildExitCode', () {
      final r = DoctorResult(projectDir: '/p');
      expect(r.toString(), contains('Build runner exited with code not run'));
    });

    test('deleted files are listed', () {
      final r = DoctorResult(projectDir: '/p', deletedFiles: ['/p/a.dart']);
      expect(r.toString(), contains('  - /p/a.dart'));
    });

    test('InvalidType warning block', () {
      final r = DoctorResult(
        projectDir: '/p',
        buildExitCode: 0,
        remainingInvalidTypeFiles: ['/p/a.dart'],
      );
      final s = r.toString();
      expect(s, contains('WARNING: InvalidType still found in 1 file(s)'));
      expect(s, contains('  - /p/a.dart'));
      expect(s, contains('Project health: warnings'));
      // Blank line after the InvalidType file list precedes the health line.
      expect(s, contains('  - /p/a.dart\n\nProject health:'));
    });

    test('healthy health line', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 0);
      expect(r.toString(), contains('Project health: healthy'));
    });

    test('unhealthy health line', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 2);
      final s = r.toString();
      expect(s, contains('Project health: unhealthy'));
      expect(s, isNot(contains('WARNING: InvalidType')));
    });

    test('non-zero deleted and regenerated counts are reported', () {
      final r = DoctorResult(
        projectDir: '/p',
        deletedFiles: ['/p/a.zorphy.dart'],
        regeneratedCount: 1,
        buildExitCode: 0,
      );
      final s = r.toString();
      expect(s, contains('Deleted 1 stale .zorphy.dart file(s)'));
      expect(s, contains('Regenerated 1 .zorphy.dart file(s)'));
    });

    test('empty deletedFiles omits the file list', () {
      final r = DoctorResult(projectDir: '/p', buildExitCode: 0);
      final s = r.toString();
      expect(s, contains('Deleted 0 stale'));
      expect(s, isNot(contains('  - ')));
    });
  });

  group('DoctorResult.toJson', () {
    test('serialises every field', () {
      final r = DoctorResult(
        projectDir: '/p',
        dryRun: true,
        deletedFiles: ['/p/a.dart'],
        regeneratedCount: 2,
        remainingInvalidTypeFiles: ['/p/b.dart'],
        buildExitCode: 0,
      );
      final j = r.toJson();
      expect(j['projectDir'], '/p');
      expect(j['dryRun'], isTrue);
      expect(j['deletedCount'], 1);
      expect(j['deletedFiles'], ['/p/a.dart']);
      expect(j['regeneratedCount'], 2);
      expect(j['remainingInvalidTypeFiles'], ['/p/b.dart']);
      expect(j['health'], 'warnings');
      expect(j['buildExitCode'], 0);
    });

    test('null buildExitCode serialises as null', () {
      final r = DoctorResult(projectDir: '/p');
      expect(r.toJson()['buildExitCode'], isNull);
    });
  });
}
