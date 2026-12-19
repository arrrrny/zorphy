#!/usr/bin/env dart

/// Zorphy CLI - A command-line tool for generating and managing Zorphy entities
///
/// This entrypoint is a thin dispatcher: the subcommands live in
/// `lib/src/cli/commands/` and the exit-code/error-stream contract in
/// `lib/src/cli/runner.dart`.
library;

import 'dart:io';

import 'package:zorphy/src/cli/runner.dart';

Future<void> main(List<String> args) async {
  exit(await runZorphyCli(args));
}
