import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'exchangeable_detector.dart';
import 'freezed_detector.dart';
import 'mapping.dart';
import 'model.dart';
import 'report.dart';
import 'rewriter.dart';

part 'cli/migrator_cli_internal.dart';

/// Model detection used by [MigratorCli.run] when none is injected: a
/// failure in here is what the CLI reports as an analysis error, and no
/// portable input makes the real detectors throw.
Future<List<FreezedClassModel>> _detectModels(List<String> files) async {
  final freezedModels = await FreezedDetector().detect(files);
  final exchangeableModels = await ExchangeableDetector().detect(files);
  return [...freezedModels, ...exchangeableModels];
}

/// Exit codes: 0 = clean, 1 = manual items present, 2 = analysis error.
class MigratorCli {
  /// Model detection for [run], injectable in tests: a failure in here is
  /// what the CLI reports as an analysis error, and no portable input makes
  /// the real detectors throw.
  ///
  /// A constructor field rather than a mutable top-level function: the CLI is
  /// exported, so a process-global would let any consumer silently replace
  /// detection for every [MigratorCli] in the isolate.
  final Future<List<FreezedClassModel>> Function(List<String> files)
  detectModels;

  MigratorCli({this.detectModels = _detectModels});

  static const exitClean = 0;
  static const exitManualItems = 1;
  static const exitAnalysisError = 2;

  static final _generatedFilePattern = RegExp(
    r'\.(freezed|g|zorphy|zorphy2)\.dart$',
  );

  /// Byte cap for the header probe that detects `part of` directives.
  ///
  /// A shared part is recognized from its header alone, so a huge source
  /// file is never read into memory. A directive past the cap is missed on
  /// purpose: the file then stays in the scan, the conservative direction
  /// (the same one an unreadable file gets), instead of silently shrinking
  /// the evidence set the detectors decide on.
  static const _headerProbeBytes = 8 * 1024;

  /// Directories never descended into: VCS metadata, tool state, build
  /// output, and build_runner's reserved tree.
  static const _prunedDirectories = {'.git', '.dart_tool', 'build', '_br_'};

  /// A `part of` directive at the start of the header, after leading
  /// whitespace and comments are stripped by [_stripLeadingTrivia].
  ///
  /// A generated part names every class in its library, which would make all
  /// of them look used, so these files must be recognized however long the
  /// license header in front of the directive is.
  static final _partOfPattern = RegExp(r'^part\s+of\s');

  Future<int> run(List<String> arguments) async {
    final parser = ArgParser()
      ..addFlag(
        'dry-run',
        abbr: 'n',
        help: 'Print unified diff, write nothing (default).',
      )
      ..addFlag('apply', abbr: 'a', help: 'Rewrite files in place.')
      ..addOption('report', abbr: 'r', help: 'Write markdown report to file.')
      ..addFlag(
        'fail-on-manual',
        help: 'Exit 1 when any construct needs manual attention.',
      )
      ..addFlag('help', abbr: 'h', negatable: false);

    final ArgResults args;
    try {
      args = parser.parse(arguments);
    } on FormatException catch (e) {
      stderr.writeln(e.message);
      return exitAnalysisError;
    }

    if (args['help'] as bool) {
      stdout.writeln(
        'Usage:\n'
        '  zorphy_migrator migrate <path> [--dry-run] [--apply] '
        '[--report <file>] [--fail-on-manual]\n',
      );
      return exitClean;
    }

    if (args.rest.length < 2 || args.rest.first != 'migrate') {
      stderr.writeln(
        'Usage: zorphy_migrator migrate <path> [--dry-run] [--apply] '
        '[--report <file>] [--fail-on-manual]',
      );
      return exitAnalysisError;
    }

    final target = args.rest[1];
    final apply = args['apply'] as bool;
    final reportPath = args['report'] as String?;
    final failOnManual = args['fail-on-manual'] as bool;

    final files = _MigratorCliInternal._collectDartFiles(target);
    if (files.isEmpty) {
      stderr.writeln('No migratable Dart files found under $target');
      return exitAnalysisError;
    }

    List<FreezedClassModel> models;
    try {
      models = await detectModels(files);
    } on Object catch (e) {
      // CLI boundary: a detector failure is an analysis-error exit, not a
      // crash.
      stderr.writeln('Analysis error: $e');
      return exitAnalysisError;
    }

    if (models.isEmpty && files.isNotEmpty) {
      // A wrong-scope invocation must not look like a clean migration.
      stderr.writeln(
        'WARNING: no @freezed or @ExchangeableObject/@ExchangeableEnum '
        'models found under $target — nothing to migrate. Is this the '
        'right directory?',
      );
      return exitManualItems;
    }

    final renderer = ZorphyRenderer(
      siblingClassNames: models.map((m) => m.name).toSet(),
    );
    final rewriter = Rewriter();
    final converted = <ConvertedClass>[];
    final manual = <ManualItem>[];
    final diffs = StringBuffer();

    // Group models by file — the detector reports absolute paths while
    // `files` may be relative, so normalize both sides.
    final byFile = <String, List<FreezedClassModel>>{};
    for (final m in models) {
      byFile.putIfAbsent(p.normalize(m.filePath), () => []).add(m);
    }

    // Prepare EVERY rewrite in memory before touching the disk: a failure
    // while preparing one file must leave all files exactly as they were.
    final planned = <String, ({String source, String revised})>{};
    for (final entry in byFile.entries) {
      final file = entry.key;
      final fileModels = entry.value;
      final source = await File(file).readAsString();

      final replacements = replacementsFor(fileModels, renderer.render);
      for (final m in fileModels) {
        // Informational items ride along on converted models too (e.g. an
        // enum wire that needs consumer glue) — the conversion is safe, the
        // report still tells the reader what to check by hand.
        manual.addAll(m.informationalItems);
        if (m.isMigratable) {
          final notes = <String>[];
          if (m.dialect == ModelDialect.exchangeableObject) {
            notes.add('@ExchangeableObject');
          }
          if (m.dialect == ModelDialect.exchangeableEnum) {
            notes.add('@ExchangeableEnum');
          }
          converted.add(ConvertedClass(m.name, file, notes));
        } else {
          manual.addAll(m.manualItems);
        }
      }

      if (replacements.isEmpty) continue;
      planned[file] = (
        source: source,
        revised: rewriter.ensureJsonAnnotationImport(
          rewriter.applySpans(source, replacements),
        ),
      );
    }

    if (apply) {
      // Prepare EVERY temp file before renaming any: a failure while writing
      // (disk full, a read-only directory, a file removed concurrently) then
      // leaves every original untouched instead of a partially migrated tree,
      // and is reported through the exit-code contract instead of escaping
      // `run()` as a stack trace.
      final prepared = <({File temp, File target})>[];
      try {
        for (final entry in planned.entries) {
          prepared.add(_MigratorCliInternal._prepareTemp(File(entry.key), entry.value.revised));
        }
        for (final entry in prepared) {
          entry.temp.renameSync(entry.target.path);
        }
      } on FileSystemException catch (e) {
        for (final entry in prepared) {
          if (entry.temp.existsSync()) {
            try {
              entry.temp.deleteSync();
            } on FileSystemException {
              // Best effort: the originals are untouched either way.
            }
          }
        }
        stderr.writeln('Apply error: $e');
        return exitAnalysisError;
      }
    } else {
      // `diffs` is only filled on the dry-run path.
      for (final entry in planned.entries) {
        diffs.write(
          rewriter.unifiedDiff(
            entry.value.source,
            entry.value.revised,
            p.relative(entry.key),
          ),
        );
      }
      if (diffs.isNotEmpty) {
        stdout.write(diffs);
      }
    }

    final report = MigrationReport(
      converted: converted,
      manualItems: manual,
      hasExchangeable: models.any((m) => m.dialect != ModelDialect.freezed),
    );
    if (reportPath != null) {
      await File(reportPath).writeAsString(report.toMarkdown());
      stdout.writeln('Report written to $reportPath');
    }

    if (manual.isNotEmpty) {
      stderr.writeln(
        '${manual.length} construct(s) need manual attention '
        '${reportPath == null ? '(run with --report for details)' : '(see $reportPath)'}',
      );
      if (failOnManual) return exitManualItems;
    }
    return exitClean;
  }
}
