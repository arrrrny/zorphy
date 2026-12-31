// Paired test for zorphy/lib/src/cli/models/doctor_result.dart (§3.9).
// DoctorHealth / DoctorResult: the health derivation (build failure wins,
// then InvalidType remnants -> warnings, else healthy) and the counts. The
// health precedence is the behavior.

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/doctor_result.dart';

void main() {
  group('DoctorResult.health', () {
    test('a non-zero build exit is unhealthy, winning over everything', () {
      final result = DoctorResult(
        projectDir: '/proj',
        buildExitCode: 1,
        remainingInvalidTypeFiles: const ['lib/bad.zorphy.dart'],
      );
      expect(result.health, DoctorHealth.unhealthy);
    });

    test('InvalidType remnants with a clean build are warnings', () {
      final result = DoctorResult(
        projectDir: '/proj',
        buildExitCode: 0,
        remainingInvalidTypeFiles: const ['lib/bad.zorphy.dart'],
      );
      expect(result.health, DoctorHealth.warnings);
      expect(result.hasInvalidType, isTrue);
    });

    test('a clean run is healthy', () {
      final result = DoctorResult(projectDir: '/proj');
      expect(result.health, DoctorHealth.healthy);
      expect(result.hasInvalidType, isFalse);
    });
  });

  group('DoctorResult counts', () {
    test('deletedCount tracks the deleted files', () {
      final result = DoctorResult(
        projectDir: '/proj',
        deletedFiles: const ['lib/a.zorphy.dart', 'lib/b.zorphy.dart'],
      );
      expect(result.deletedCount, 2);
    });

    test('the report renders the header and directory', () {
      final result = DoctorResult(projectDir: '/some/project');
      expect(result.toString(), contains('Zorphy Doctor Report'));
      expect(result.toString(), contains('Directory: /some/project'));
    });
  });
}
