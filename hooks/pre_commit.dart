import 'package:hooksman/hooksman.dart';

/// Single-quotes each path for the `bash -c` command hooksman runs, so a
/// staged filename with spaces, quotes or `$(...)` stays one inert argument.
String _quoted(Iterable<String> files) =>
    files.map((f) => "'${f.replaceAll("'", r"'\''")}'").join(' ');

/// Pre-commit checks over staged files, registered by
/// `dart run hooksman register` (see scripts.yaml `hooks.install`).
///
/// Bypass for bot/CI commits: hooksman's shim honours `HOOKSMAN=0`,
/// `SKIP=1` and `SKIP=true`, so no automation is ever blocked by this hook.
Hook main() {
  return PreCommitHook(
    runInParallel: false,
    tasks: [
      ShellTask(
        name: 'Format staged Dart',
        include: [Glob('**.dart')],
        exclude: [
          Glob('**.g.dart'),
          Glob('**.zorphy.dart'),
          Glob('hooks/_/**'),
        ],
        commands: (files) => [
          'dart format --output=none --set-exit-if-changed ${_quoted(files)}',
        ],
      ),
      ShellTask(
        name: 'Analyze staged Dart',
        include: [Glob('**.dart')],
        exclude: [
          Glob('**.g.dart'),
          Glob('**.zorphy.dart'),
          Glob('hooks/_/**'),
        ],
        commands: (files) => ['dart analyze --fatal-infos ${_quoted(files)}'],
      ),
      ShellTask(
        name: 'Version sync',
        include: [Glob('pubspec.yaml'), Glob('**/pubspec.yaml')],
        commands: (_) => ['bash scripts/check_version_sync.sh'],
      ),
      // Advisory only: the TDD gate diffs committed history, so it cannot see
      // the staged change yet, and CI still enforces it on the PR. A warning
      // here surfaces the missing cycle-log entry early without blocking a
      // commit that CI may legitimately accept (e.g. a fixture-only edit).
      ShellTask(
        name: 'TDD artifact gate (advisory)',
        include: [Glob('**/lib/**.dart')],
        exclude: [Glob('**.g.dart'), Glob('**.zorphy.dart')],
        commands: (_) => [
          'bash scripts/tdd_artifact_gate.sh '
              '|| echo "tdd_artifact_gate: advisory in pre-commit; CI enforces it on the PR"',
        ],
      ),
    ],
  );
}
