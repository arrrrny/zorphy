import 'dart:io';

import 'package:test/test.dart';

/// The mutation sweep verifies every scoped source is `dart format`-clean
/// before it grades a mutant (`scripts/mutation_test_command.sh`, the last
/// step of the manifest's first rung).
///
/// That check is a preflight, not a finding: a single unformatted scoped file
/// makes `mutation_test` abort with "Running the test commands failed with
/// unmodified code!" and the ratchet then reports a MISSING REPORT block with
/// no mutant graded at all (issue #1105). The drift that triggered it came
/// from a formatter release, not from the promoted batch, so nothing in the
/// batch itself could explain the failure.
///
/// This test pins the invariant to the same check the sweep runs, so the
/// next formatter drift is a named failing test instead of an anonymous
/// aborted sweep. It is deliberately version-aware: the expected style is
/// whatever the SDK on `PATH` formats to, exactly like the CI `format` job.
void main() {
  final manifest = File('mutation-scope.xml');
  final source = manifest.readAsStringSync();

  List<String> files() =>
      RegExp(r'<file>(.*?)</file>')
          .allMatches(source)
          .map((match) => match.group(1)!.trim())
          .toList();

  test('the manifest keeps the non-writing format check', () {
    final commands = RegExp(
      r'<command\b[^>]*>(.*?)</command>',
      dotAll: true,
    ).allMatches(source).map((match) => match.group(1)!.trim());
    expect(
      commands.any((command) => command.contains('mutation_test_command.sh')),
      isTrue,
      reason:
          'the format check lives in scripts/mutation_test_command.sh and is '
          'reached through this rung; without the rung no scoped source is '
          'checked at all',
    );

    final script = File(
      '${Directory.current.parent.path}/scripts/mutation_test_command.sh',
    ).readAsStringSync();
    expect(
      script,
      contains('dart format --output=none --set-exit-if-changed'),
      reason:
          'the rung must keep a NON-WRITING format check: a sweep must never '
          'reformat the tree it is grading',
    );
  });

  test('every scoped source is dart format clean', () {
    final entries = files();
    expect(
      entries,
      isNotEmpty,
      reason: 'the manifest must declare the sources the sweep grades',
    );

    final result = Process.runSync(Platform.resolvedExecutable, <String>[
      'format',
      '--output=none',
      '--set-exit-if-changed',
      ...entries,
    ], workingDirectory: Directory.current.path);

    expect(
      result.exitCode,
      0,
      reason:
          'an unformatted scoped source aborts the mutation sweep before any '
          'mutant is graded ("Running the test commands failed with unmodified '
          'code!"). Format the files it names with the SDK that runs the '
          'sweep:\n${result.stdout}${result.stderr}',
    );
  });
}
