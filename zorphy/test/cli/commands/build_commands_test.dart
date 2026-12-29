import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/build_commands.dart';
import 'package:zorphy/src/cli/utils/signal_forwarding.dart';

Future<int?> _run(Command<int> command, List<String> args) =>
    (CommandRunner<int>('zorphy_cli', '')..addCommand(command)).run(args);

void main() {
  group('shellExitCode', () {
    test('a normal code is unchanged', () {
      expect(shellExitCode(0), 0);
      expect(shellExitCode(4), 4);
    });

    test('a signalled child maps to 128 + signal', () {
      expect(shellExitCode(-15), 143); // SIGTERM
      expect(shellExitCode(-2), 130); // SIGINT
    });
  });

  group('runBuildRunner', () {
    test('runs the child and forwards its exit code', () async {
      // `dart --version` is the cheapest real child: it exercises the actual
      // Process.start path without a build_runner run.
      expect(await runBuildRunner(['--version']), 0);
      // A non-zero code must be forwarded too: `dart --bogus-flag` exits 64.
      // Without this case a stub that always returned 0 would pass.
      expect(await runBuildRunner(['--bogus-flag']), 64);
    });
  });

  group('runBuildRunner', () {
    test('runs the child and forwards its exit code', () async {
      // `dart --version` is the cheapest real child: it exercises the actual
      // Process.start path without a build_runner run.
      expect(await runBuildRunner(['--version']), 0);
    });
  });

  group('BuildCommand', () {
    test('passes the default build_runner arguments', () async {
      final seen = <List<String>>[];
      final code = await _run(
        BuildCommand(
          buildRunner: (args) async {
            seen.add(args);
            return 0;
          },
        ),
        ['build'],
      );
      expect(code, 0);
      expect(seen.single, [
        'run',
        'build_runner',
        'build',
        '--delete-conflicting-outputs',
      ]);
    });

    test('--clean runs clean then build as two separate invocations', () async {
      final seen = <List<String>>[];
      await _run(
        BuildCommand(
          buildRunner: (args) async {
            seen.add(args);
            return 0;
          },
        ),
        ['build', '--clean'],
      );
      // The bug ran a single `clean build` invocation; build_runner dispatches
      // on the first subcommand and never builds. Two invocations are required:
      // clean, then build with the parity flag.
      expect(seen, [
        ['run', 'build_runner', 'clean'],
        ['run', 'build_runner', 'build', '--delete-conflicting-outputs'],
      ]);
    });

    test('a failing clean short-circuits and does not run build', () async {
      final seen = <List<String>>[];
      final code = await _run(
        BuildCommand(
          buildRunner: (args) async {
            seen.add(args);
            final isCleanOnly =
                args.contains('clean') && !args.contains('build');
            return isCleanOnly ? 3 : 7;
          },
        ),
        ['build', '--clean'],
      );
      expect(code, 3, reason: 'clean failure is returned, not masked by build');
      expect(seen, [
        ['run', 'build_runner', 'clean'],
      ]);
    });

    test('the child exit code is returned', () async {
      final code = await _run(BuildCommand(buildRunner: (args) async => 5), [
        'build',
      ]);
      expect(code, 5);
    });

    test('--watch is rejected: watching is its own subcommand', () async {
      await expectLater(
        _run(BuildCommand(buildRunner: (args) async => 0), [
          'build',
          '--watch',
        ]),
        throwsA(isA<UsageException>()),
      );
    });
  });

  group('WatchCommand', () {
    test('passes the watch arguments', () async {
      final seen = <List<String>>[];
      final code = await _run(
        WatchCommand(
          buildRunner: (args) async {
            seen.add(args);
            return 0;
          },
        ),
        ['watch'],
      );
      expect(code, 0);
      expect(seen.single, [
        'run',
        'build_runner',
        'watch',
        '--delete-conflicting-outputs',
      ]);
    });

    test('the child exit code is returned', () async {
      final code = await _run(WatchCommand(buildRunner: (args) async => 130), [
        'watch',
      ]);
      expect(code, 130);
    });
  });
}
