import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

/// Model-level pins for [DoctorResult] — formatting, JSON shape and the
/// derived `health` verdict.
///
/// `DoctorService.run()` itself is pinned by exactly one suite,
/// `test/runtime/doctor_service_test.dart`; it lives under `test/runtime`
/// because that is the directory the mutation sweep runs
/// (`scripts/mutation_test_command.sh`). Keeping the `run()` scenarios here as
/// well would give the same behaviour two authorities, so this file stops at
/// the result model.
void main() {
  group('DoctorResult', () {
    test('toString formats healthy result correctly', () {
      final result = DoctorResult(
        projectDir: '/tmp/test',
        deletedFiles: ['/tmp/test/lib/a.zorphy.dart'],
        regeneratedCount: 1,
        buildExitCode: 0,
      );

      final output = result.toString();
      expect(output, contains('Zorphy Doctor Report'));
      expect(output, contains('Deleted 1 stale .zorphy.dart file(s)'));
      expect(output, contains('Regenerated 1 .zorphy.dart file(s)'));
      expect(output, contains('Project health: healthy'));
    });

    test('toString formats dry-run result correctly', () {
      final result = DoctorResult(
        projectDir: '/tmp/test',
        deletedFiles: ['/tmp/test/lib/a.zorphy.dart'],
        dryRun: true,
      );

      final output = result.toString();
      expect(output, contains('dry-run (no changes made)'));
      expect(
        output,
        contains(
          'Would run: dart run build_runner build --delete-conflicting-outputs',
        ),
      );
    });

    test('toString formats warnings result correctly', () {
      final result = DoctorResult(
        projectDir: '/tmp/test',
        regeneratedCount: 2,
        remainingInvalidTypeFiles: ['/tmp/test/lib/a.zorphy.dart'],
        buildExitCode: 0,
      );

      final output = result.toString();
      expect(output, contains('WARNING: InvalidType still found'));
      expect(output, contains('Project health: warnings'));
    });

    test('toString formats unhealthy result correctly', () {
      final result = DoctorResult(projectDir: '/tmp/test', buildExitCode: 1);

      final output = result.toString();
      expect(output, contains('Project health: unhealthy'));
    });

    test('toJson contains all fields', () {
      final result = DoctorResult(
        projectDir: '/tmp/test',
        deletedFiles: ['a.dart', 'b.dart'],
        regeneratedCount: 2,
        remainingInvalidTypeFiles: ['a.dart'],
        dryRun: true,
        buildExitCode: 0,
      );

      final json = result.toJson();
      expect(json['projectDir'], equals('/tmp/test'));
      expect(json['dryRun'], isTrue);
      expect(json['deletedCount'], equals(2));
      expect(json['regeneratedCount'], equals(2));
      expect(json['health'], equals('warnings'));
      expect(json['buildExitCode'], equals(0));
    });

    test('health is healthy when no issues', () {
      final result = DoctorResult(projectDir: '/tmp', buildExitCode: 0);
      expect(result.health, equals(DoctorHealth.healthy));
    });

    test('health is warnings when InvalidType remains', () {
      final result = DoctorResult(
        projectDir: '/tmp',
        buildExitCode: 0,
        remainingInvalidTypeFiles: ['a.dart'],
      );
      expect(result.health, equals(DoctorHealth.warnings));
    });

    test('health is unhealthy when build fails', () {
      final result = DoctorResult(projectDir: '/tmp', buildExitCode: 1);
      expect(result.health, equals(DoctorHealth.unhealthy));
    });
  });
}
