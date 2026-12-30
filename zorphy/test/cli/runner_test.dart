import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/entity_commands.dart';
import 'package:zorphy/src/cli/commands/update_commands.dart';
import 'package:zorphy/src/cli/runner.dart';

void main() {
  group('runZorphyCli', () {
    test('the default sinks are the process stdout/stderr', () async {
      expect(await runZorphyCli(['-v']), 0);
    });

    test('an unexpected error is a runtime failure (exit 1)', () async {
      final tmp = await Directory.systemTemp.createTemp('zorphy_runner_');
      addTearDown(() => tmp.delete(recursive: true));
      final file = File('${tmp.path}/payload.json');
      await file.writeAsString('[1, 2, 3]');
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['from-json', file.path],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 1);
      expect(err.toString(), contains('Error:'));
    });

    test('top-level -v prints the version to the output sink', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runZorphyCli(['-v'], output: out, errorOutput: err);
      expect(code, 0);
      expect(out.toString(), contains('Zorphy CLI version'));
      expect(err.toString(), isEmpty);
    });

    test('--version before a subcommand wins over the subcommand', () async {
      final out = StringBuffer();
      final code = await runZorphyCli(
        ['--version', 'create'],
        output: out,
        errorOutput: StringBuffer(),
      );
      expect(code, 0);
      expect(out.toString(), contains('Zorphy CLI version'));
    });

    test(
      'a subcommand -v is a usage error on stderr, not the version',
      () async {
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runZorphyCli(
          ['create', '-v', '--name', 'X'],
          output: out,
          errorOutput: err,
        );
        expect(code, 2);
        expect(out.toString(), isEmpty);
        expect(err.toString(), isNot(contains('Zorphy CLI version')));
      },
    );

    test('an unknown option is a usage error with exit code 2', () async {
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['create', '--bogus-option'],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 2);
      expect(err.toString(), contains('bogus-option'));
    });

    test('a usage error keeps its usage text on stderr', () async {
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['create', '--bogus-option'],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 2);
      expect(err.toString(), contains('Usage:'));
    });

    test('an unknown command is a usage error with exit code 2', () async {
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['not-a-command'],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 2);
      expect(err.toString(), isNotEmpty);
    });

    test('a malformed field list is a usage error with exit code 2', () async {
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['create', '--name', 'X', '--field', 'a:(int'],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 2);
      expect(err.toString(), contains('Unmatched'));
    });

    test('an invalid variant is a usage error with exit code 2', () async {
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['create', '--name', 'X', '--variant', 'nocolon'],
        output: StringBuffer(),
        errorOutput: err,
      );
      expect(code, 2);
      expect(err.toString(), contains('Invalid variant format'));
    });

    test('a runtime failure keeps exit code 1', () async {
      final code = await runZorphyCli(
        ['from-json', '/definitely/not/here-1200.json'],
        output: StringBuffer(),
        errorOutput: StringBuffer(),
      );
      expect(code, 1);
    });

    test(
      'a missing from-json path is a usage error with exit code 2',
      () async {
        final code = await runZorphyCli(
          ['from-json'],
          output: StringBuffer(),
          errorOutput: StringBuffer(),
        );
        expect(code, 2);
      },
    );

    test('a successful command returns 0', () async {
      final dir = await Directory.systemTemp.createTemp('zorphy_runner_');
      addTearDown(() => dir.delete(recursive: true));
      final code = await runZorphyCli(
        ['list', '--output', dir.path],
        output: StringBuffer(),
        errorOutput: StringBuffer(),
      );
      expect(code, 0);
    });

    test(
      'a successful command writes its result to the injected sink',
      () async {
        final dir = await Directory.systemTemp.createTemp('zorphy_runner_');
        addTearDown(() => dir.delete(recursive: true));
        final out = StringBuffer();
        final err = StringBuffer();
        final code = await runZorphyCli(
          ['list', '--output', dir.path],
          output: out,
          errorOutput: err,
        );
        expect(code, 0);
        expect(out.toString(), contains('Zorphy v3 declarations'));
        expect(err.toString(), isEmpty);
      },
    );

    test('a command runtime error writes to the injected error sink', () async {
      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runZorphyCli(
        ['from-json', '/definitely/not/here-1228.json'],
        output: out,
        errorOutput: err,
      );
      expect(code, 1);
      expect(out.toString(), isEmpty);
      expect(err.toString(), contains('File not found'));
    });
  });

  group('buildZorphyRunner', () {
    test('the self-update command receives the runner output sink', () {
      final out = StringBuffer();
      final runner = buildZorphyRunner(output: out);
      final command = runner.commands['self-update'];
      expect(command, isA<SelfUpdateCommand>());
      expect((command! as SelfUpdateCommand).out, same(out));
    });

    // Review of #1497, #18: the paired runner test did not assert the three
    // mutation registrations, so removing any would have gone unnoticed.
    test('remove-field / add-variant / add-index are registered with the injected sinks', () {
      final out = StringBuffer();
      final err = StringBuffer();
      final runner = buildZorphyRunner(output: out, errorOutput: err);
      final remove = runner.commands['remove-field']! as RemoveFieldCommand;
      final addVariant = runner.commands['add-variant']! as AddVariantCommand;
      final addIndex = runner.commands['add-index']! as AddIndexCommand;
      expect(remove, isA<RemoveFieldCommand>());
      expect(addVariant, isA<AddVariantCommand>());
      expect(addIndex, isA<AddIndexCommand>());
      expect(remove.out, same(out));
      expect(remove.err, same(err));
      expect(addVariant.out, same(out));
      expect(addVariant.err, same(err));
      expect(addIndex.out, same(out));
      expect(addIndex.err, same(err));
    });
  });

  group('process-level streams', () {
    Future<ProcessResult> runCli(List<String> args) => Process.run(
      Platform.resolvedExecutable,
      ['run', 'bin/zorphy_cli.dart', ...args],
    );

    test('a usage error lands on stderr with exit code 2', () async {
      final result = await runCli(['create', '--bogus-option']);
      expect(result.exitCode, 2);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('bogus-option'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('a runtime error lands on stderr with exit code 1', () async {
      final result = await runCli([
        'from-json',
        '/definitely/not/here-1200.json',
      ]);
      expect(result.exitCode, 1);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('File not found'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the version lands on stdout with exit code 0', () async {
      final result = await runCli(['-v']);
      expect(result.exitCode, 0);
      expect(result.stdout, contains('Zorphy CLI version'));
      expect(result.stderr, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
