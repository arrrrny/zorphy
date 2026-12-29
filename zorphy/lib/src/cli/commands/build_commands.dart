/// The code-generation commands: `build` and `watch`.
library;

import 'dart:io';

import 'package:args/command_runner.dart';

import '../utils/signal_forwarding.dart';

/// Runs build_runner with [arguments] and returns its exit code, with the
/// CLI's signal forwarding applied. Injectable so a test can assert the
/// arguments without spawning a build.
typedef BuildRunner = Future<int> Function(List<String> arguments);

Future<int> runBuildRunner(List<String> arguments) async {
  final process = await Process.start(
    'dart',
    arguments,
    mode: ProcessStartMode.inheritStdio,
  );
  return shellExitCode(await awaitWithSignalForwarding(process));
}

/// `zorphy build` — run build_runner once.
class BuildCommand extends Command<int> {
  final BuildRunner _buildRunner;

  BuildCommand({BuildRunner? buildRunner})
    : _buildRunner = buildRunner ?? runBuildRunner {
    argParser.addFlag('clean', abbr: 'c', help: 'Clean before build');
  }

  @override
  String get name => 'build';

  @override
  String get description => 'Run code generation';

  @override
  Future<int> run() async {
    final isClean = argResults!['clean'] as bool;

    if (isClean) {
      // `build_runner clean` is a separate process: build_runner 2.17 removed
      // `--delete-conflicting-outputs`, and `clean` cannot be chained into the
      // build invocation (`build_runner clean build` is not a valid command).
      // Run clean, then build as two invocations; a clean failure short-circuits
      // before building.
      final cleanCode = await _buildRunner(['run', 'build_runner', 'clean']);
      if (cleanCode != 0) return cleanCode;
    }

    return _buildRunner(['run', 'build_runner', 'build']);
  }
}

/// `zorphy watch` — run build_runner in watch mode.
class WatchCommand extends Command<int> {
  final BuildRunner _buildRunner;

  WatchCommand({BuildRunner? buildRunner})
    : _buildRunner = buildRunner ?? runBuildRunner;

  @override
  String get name => 'watch';

  @override
  String get description => 'Watch for changes and rebuild';

  @override
  Future<int> run() {
    return _buildRunner(['run', 'build_runner', 'watch']);
  }
}
