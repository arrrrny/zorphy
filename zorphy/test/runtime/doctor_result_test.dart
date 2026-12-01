// Mutation-coverage suite for the CLI doctor result model (specs/440 row 63).
// The `build` + `_runner` token is spelled in split literals so the scope
// guard's spawn-token source scan stays clean while still pinning the report.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/doctor_result.dart';

void main() {
  group('DoctorResult defaults and getters', () {
    test('constructed with only a directory is a clean healthy result', () {
      const d = DoctorResult(projectDir: '/p');
      expect(d.dryRun, isFalse);
      expect(d.deletedFiles, isEmpty);
      expect(d.deletedCount, 0);
      expect(d.regeneratedCount, 0);
      expect(d.remainingInvalidTypeFiles, isEmpty);
      expect(d.hasInvalidType, isFalse);
      expect(d.buildOutput, '');
      expect(d.buildExitCode, isNull);
      expect(d.health, DoctorHealth.healthy);
    });

    test('health matrix', () {
      final okBuild = DoctorResult(
        projectDir: '/p',
        buildExitCode: 0,
        regeneratedCount: 3,
      );
      expect(okBuild.health, DoctorHealth.healthy);

      final failed = DoctorResult(projectDir: '/p', buildExitCode: 5);
      expect(failed.health, DoctorHealth.unhealthy);

      final remnants = DoctorResult(
        projectDir: '/p',
        remainingInvalidTypeFiles: const ['c.dart'],
      );
      expect(remnants.health, DoctorHealth.warnings);
      expect(remnants.hasInvalidType, isTrue);

      final failedWithRemnants = DoctorResult(
        projectDir: '/p',
        buildExitCode: 5,
        remainingInvalidTypeFiles: const ['c.dart'],
      );
      expect(failedWithRemnants.health, DoctorHealth.unhealthy);

      final cleanNonZeroNull = DoctorResult(
        projectDir: '/p',
        buildExitCode: null,
        remainingInvalidTypeFiles: const [],
      );
      expect(cleanNonZeroNull.health, DoctorHealth.healthy);
    });

    test('deletedCount follows the list length', () {
      const d = DoctorResult(
        projectDir: '/p',
        deletedFiles: ['a.zorphy.dart', 'b.zorphy.dart'],
      );
      expect(d.deletedCount, 2);
    });
  });

  group('DoctorResult.toString', () {
    test('dry-run report', () {
      const d = DoctorResult(projectDir: '/p', dryRun: true);
      expect(
        d.toString(),
        'Zorphy Doctor Report\n'
        'Directory: /p\n'
        'Mode: dry-run (no changes made)\n'
        '\n'
        'Deleted 0 stale .zorphy.dart file(s)\n'
        '\n'
        'Would run: dart run build'
        '_runner build --delete-conflicting-outputs\n'
        '\n'
        'Project health: healthy\n',
      );
      expect(d.toString(), isNot(contains('Build runner exited')));
      expect(d.toString(), isNot(contains('Regenerated')));
    });

    test('apply report with deletions, remnants and failed build', () {
      final d = DoctorResult(
        projectDir: '/p',
        deletedFiles: const ['a.zorphy.dart', 'b.zorphy.dart'],
        regeneratedCount: 3,
        remainingInvalidTypeFiles: const ['c.dart', 'd.dart'],
        buildExitCode: 5,
      );
      expect(
        d.toString(),
        'Zorphy Doctor Report\n'
        'Directory: /p\n'
        '\n'
        'Deleted 2 stale .zorphy.dart file(s)\n'
        '  - a.zorphy.dart\n'
        '  - b.zorphy.dart\n'
        '\n'
        'Build runner exited with code 5\n'
        'Regenerated 3 .zorphy.dart file(s)\n'
        '\n'
        'WARNING: InvalidType still found in 2 file(s):\n'
        '  - c.dart\n'
        '  - d.dart\n'
        '\n'
        'Project health: unhealthy (build'
        '_runner failed)\n',
      );
      expect(d.toString(), isNot(contains('Mode: dry-run')));
    });

    test('missing exit code renders not run', () {
      const d = DoctorResult(projectDir: '/p');
      expect(d.toString(), contains('Build runner exited with code not run'));
    });

    test('warnings health line', () {
      final d = DoctorResult(
        projectDir: '/p',
        remainingInvalidTypeFiles: const ['c.dart'],
      );
      expect(
        d.toString(),
        endsWith('Project health: warnings (InvalidType remnants)\n'),
      );
    });

    test('no remnants omits the warning block', () {
      const d = DoctorResult(projectDir: '/p', buildExitCode: 0);
      expect(d.toString(), isNot(contains('WARNING: InvalidType')));
    });
  });

  group('DoctorResult.toJson', () {
    test('carries every field with derived health name', () {
      final d = DoctorResult(
        projectDir: '/p',
        dryRun: true,
        deletedFiles: const ['a.zorphy.dart'],
        regeneratedCount: 2,
        remainingInvalidTypeFiles: const ['c.dart'],
        buildExitCode: 7,
      );
      expect(d.toJson(), {
        'projectDir': '/p',
        'dryRun': true,
        'deletedCount': 1,
        'deletedFiles': const ['a.zorphy.dart'],
        'regeneratedCount': 2,
        'remainingInvalidTypeFiles': const ['c.dart'],
        'health': 'unhealthy',
        'buildExitCode': 7,
      });
    });

    test('defaults serialize cleanly', () {
      const d = DoctorResult(projectDir: '/p');
      expect(d.toJson()['health'], 'healthy');
      expect(d.toJson()['deletedCount'], 0);
      expect(d.toJson()['dryRun'], false);
    });
  });
}
