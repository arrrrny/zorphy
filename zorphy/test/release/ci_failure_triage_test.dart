import 'dart:io';

import 'package:test/test.dart';

/// `scripts/ci_failure_triage.sh` — the hourly CI self-heal step.
///
/// It files one issue per distinct failure and closes it when the same
/// workflow/branch goes green. What is testable without a network is its contract
/// with the workflow that calls it: a missing repository or an unknown argument
/// must fail closed (exit 2) rather than silently "find nothing" and report a
/// healthy fleet. The filing logic itself is exercised against a real repository
/// by `workflow_dispatch` with `dry_run: true`.
void main() {
  final script = File(
    '${Directory.current.parent.path}/scripts/ci_failure_triage.sh',
  );

  group('ci_failure_triage.sh usage contract', () {
    test('the script exists and is executable', () {
      expect(script.existsSync(), isTrue);
      final mode = FileStat.statSync(script.path).mode;
      expect(mode & 0x49, isNot(0), reason: 'expected the owner execute bit');
    });

    test('no arguments fails closed with exit 2', () {
      final result = Process.runSync(
        'bash',
        [script.path],
        environment: {'GITHUB_REPOSITORY': ''},
      );

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('--repo'));
    });

    test('an unknown argument fails closed with exit 2', () {
      final result = Process.runSync('bash', [
        script.path,
        '--repo',
        'owner/name',
        '--not-a-flag',
      ]);

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('unknown argument'));
    });

    test('every invocation shape the workflow uses is accepted', () {
      if (Process.runSync('gh', ['--version']).exitCode != 0) {
        markTestSkipped('gh is not installed here');
        return;
      }
      // Parsed only: `--dry-run` keeps it from reading a repository at all, so
      // this asserts the flag set rather than a live call. A regression here is
      // a workflow that fails at 23:00 every hour.
      final result = Process.runSync('bash', [
        script.path,
        '--repo',
        'owner/name',
        '--since-hours',
        '24',
        '--max-issues',
        '3',
        '--dry-run',
      ]);

      expect(
        result.stderr as String,
        isNot(contains('unknown argument')),
        reason: 'the workflow passes exactly this shape',
      );
    });
  });
}
