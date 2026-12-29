#!/usr/bin/env dart

/// `dart run zorphy:migrate_v3` — v2 -> v3 AST migration codemod.
///
/// Dry-run by default; `--apply` rewrites files in place and deletes stale
/// 2.x `<file>.zorphy.dart` parts. The executable and MCP `migrate_v3` tool
/// share [MigrateV3Runner].
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:zorphy/src/migration/migrate_v3_runner.dart';
import 'package:zorphy/src/version.dart';

const _version = packageVersion;

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addFlag('apply', abbr: 'a', help: 'Rewrite files in place.')
    ..addFlag('version', help: 'Print the codemod version and exit.')
    ..addFlag('help', abbr: 'h', negatable: false);

  final ArgResults parsed;
  try {
    parsed = parser.parse(args);
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    exit(2);
  }

  if (parsed['version'] as bool) {
    stdout.writeln('zorphy migrate_v3 $_version');
    return;
  }
  if (parsed['help'] as bool || parsed.rest.isEmpty) {
    stdout.writeln(
      'Usage:\n'
      '  dart run zorphy:migrate_v3 <path> [--apply]\n\n'
      'Migrates v2 @Zorphy / @ZorphySealed annotations and .fromJson / '
      '.toJson\ncall sites to the zero-preset v3 archetypes and wire codecs. '
      'Dry-run by default.',
    );
    exit(parsed.rest.isEmpty && parsed['help'] == false ? 2 : 0);
  }

  final result = await const MigrateV3Runner().run(
    target: parsed.rest.first,
    apply: parsed['apply'] as bool,
  );
  if (result.output.isNotEmpty) {
    for (final line in result.output.split('\n')) {
      if (line.startsWith('Warning:') || line.startsWith('Failed to delete')) {
        stderr.writeln(line);
      } else {
        stdout.writeln(line);
      }
    }
  }
  if (result.exitCode != 0) exit(result.exitCode);
}
