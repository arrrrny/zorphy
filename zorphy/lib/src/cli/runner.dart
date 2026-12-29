/// The CLI dispatcher: builds the command runner, scopes the global version
/// flag, and turns failures into exit codes.
///
/// Exit-code contract: `0` success, `1` runtime error, `2` usage error
/// (`args`' [UsageException], a malformed `--field` list, or invalid
/// arguments). Errors are written to stderr; stdout carries only results.
library;

import 'dart:io';

import 'package:args/command_runner.dart';

import '../version.dart';
import 'commands/build_commands.dart';
import 'commands/entity_commands.dart';
import 'commands/inspect_commands.dart';
import 'commands/update_commands.dart';
import 'utils/field_parser.dart';

/// Builds the runner with every subcommand registered.
///
/// [output] and [errorOutput] are forwarded to the commands that accept them,
/// so a caller can capture CLI output without spawning a process.
CommandRunner<int> buildZorphyRunner({
  StringSink? output,
  StringSink? errorOutput,
}) =>
    CommandRunner<int>(
        'zorphy_cli',
        'Zorphy Entity Generator for AI Agents & Developers',
      )
      ..addCommand(CreateCommand(output: output, errorOutput: errorOutput))
      ..addCommand(NewCommand(output: output, errorOutput: errorOutput))
      ..addCommand(EnumCommand(output: output, errorOutput: errorOutput))
      ..addCommand(AddFieldCommand(output: output, errorOutput: errorOutput))
      ..addCommand(RemoveFieldCommand(output: output, errorOutput: errorOutput))
      ..addCommand(AddVariantCommand(output: output, errorOutput: errorOutput))
      ..addCommand(AddIndexCommand(output: output, errorOutput: errorOutput))
      ..addCommand(ListCommand(output: output, errorOutput: errorOutput))
      ..addCommand(BuildCommand())
      ..addCommand(WatchCommand())
      ..addCommand(FromJsonCommand(output: output, errorOutput: errorOutput))
      ..addCommand(ValidateCommand(output: output, errorOutput: errorOutput))
      ..addCommand(SelfUpdateCommand(output: output))
      ..addCommand(DoctorCommand(output: output, errorOutput: errorOutput));

/// Whether [args] asks for the CLI version at the TOP LEVEL only.
///
/// `-v`/`--version` is a global flag, so it is honored only as a leading flag
/// before any subcommand and never after `--`: `zorphy -v` and
/// `zorphy --version create` print the version, while `zorphy create -v` hands
/// `-v` to the subcommand (which rejects it as an unknown option).
bool wantsVersion(List<String> args) {
  for (final arg in args) {
    if (arg == '--') return false;
    if (arg == '-v' || arg == '--version') return true;
    if (!arg.startsWith('-')) return false;
  }
  return false;
}

/// Runs the CLI and returns the process exit code.
///
/// [output] and [errorOutput] default to stdout/stderr and are injectable so a
/// test can assert the stream a message lands on without spawning a process.
Future<int> runZorphyCli(
  List<String> args, {
  StringSink? output,
  StringSink? errorOutput,
}) async {
  final out = output ?? stdout;
  final err = errorOutput ?? stderr;

  if (wantsVersion(args)) {
    out.writeln('Zorphy CLI version $packageVersion');
    return 0;
  }

  try {
    return await buildZorphyRunner(output: out, errorOutput: err).run(args) ??
        0;
  } on UsageException catch (e) {
    err.writeln(e);
    return 2;
  } on FieldListFormatException catch (e) {
    err.writeln('Error: ${e.message}');
    return 2;
  } on ArgumentError catch (e) {
    err.writeln('Error: ${e.message}');
    return 2;
  } on Object catch (e) {
    err.writeln('Error: $e');
    return 1;
  }
}
