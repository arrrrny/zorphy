import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/file_system/physical_file_system.dart';
import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'exchangeable_detector.dart';
import 'freezed_detector.dart';
import 'mapping.dart';
import 'model.dart';
import 'report.dart';
import 'rewriter.dart';
import 'version.dart';

part 'cli/migrator_cli_internal.dart';

/// Model detection used by [MigratorCli.run] when none is injected: a
/// failure in here is what the CLI reports as an analysis error, and no
/// portable input makes the real detectors throw.
Future<List<FreezedClassModel>> _detectModels(List<String> files) async {
  // ONE AnalysisContextCollection for the whole run: both detectors analyze
  // the same files, so sharing the collection avoids 2x analysis time/memory
  // (issue #1459).
  final roots = <String>{for (final f in files) p.dirname(f)}.toList();
  final collection = AnalysisContextCollection(
    includedPaths: roots,
    resourceProvider: PhysicalResourceProvider.INSTANCE,
  );
  final freezedModels = await FreezedDetector().detect(
    files,
    collection: collection,
  );
  final exchangeableModels = await ExchangeableDetector().detect(
    files,
    collection: collection,
  );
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
  /// license header in front of the directive is. BUT a hand-written part
  /// holding real models must not be skipped (issue #1459) — the skip below
  /// now requires a generation marker on top of the `part of` header.
  static final _partOfPattern = RegExp(r'^part\s+of\s');

  /// A generation banner in a part file's header, marking it as generated
  /// (and therefore safe to skip). Hand-written parts carry no such banner.
  static final _generatedMarker = RegExp(
    r'^//\s*(@generated|generated|auto[- ]?generated)\b',
    multiLine: true,
    caseSensitive: false,
  );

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
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addFlag('version', abbr: 'v', negatable: false);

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
        '[--report <file>] [--fail-on-manual]\n'
        '  zorphy_migrator --version\n',
      );
      return exitClean;
    }

    if (args['version'] as bool) {
      stdout.writeln(packageVersion);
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

    final files = _collectDartFiles(target);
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
        revised: rewriter.revise(source, replacements),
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
          prepared.add(
            _MigratorCliInternal._prepareTemp(
              File(entry.key),
              entry.value.revised,
            ),
          );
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

  List<String> _collectDartFiles(String target) {
    final entity = FileSystemEntity.typeSync(target);
    final files = <String>[];

    bool skip(File file) =>
        _generatedFilePattern.hasMatch(file.path) ||
        file.path
            .split(Platform.pathSeparator)
            .any((seg) => seg.startsWith('.') || seg == 'build');

    if (entity == FileSystemEntityType.file) {
      final f = File(target);
      if (f.path.endsWith('.dart') && !skip(f)) files.add(f.absolute.path);
    } else if (entity == FileSystemEntityType.directory) {
      // One explicit walk covers a package root's `test/` and
      // `integration_test/` too: adding them as extra roots only produced
      // duplicates the final `toSet()` removed.
      //
      // `followLinks: false` is deliberate: with links followed, a symlink
      // cycle duplicates the whole tree and a link out of the target root
      // scans (and later rewrites) files the caller never named. A pruned
      // directory is skipped before it is descended into, not filtered after
      // its files were already walked.
      final pending = <Directory>[Directory(target)];
      while (pending.isNotEmpty) {
        final dir = pending.removeLast();
        final List<FileSystemEntity> entries;
        try {
          entries = dir.listSync(followLinks: false);
        } on FileSystemException {
          // An unreadable directory is skipped, not fatal: the files found
          // elsewhere are still worth scanning.
          continue;
        }
        for (final e in entries) {
          if (e is Directory) {
            if (_prunedDirectories.contains(p.basename(e.path))) continue;
            pending.add(e);
          } else if (e is File && e.path.endsWith('.dart') && !skip(e)) {
            files.add(e.absolute.path);
          }
          // A Link is left alone on purpose: following it is exactly how a
          // cycle or an out-of-tree scan happens.
        }
      }
    }
    // Shared parts (zorphy 3.0's `lib/_br_/<name>.part.dart`) are generated
    // code too, but no extension rule catches them — and scanning them makes
    // every class look used, because a generated part names all of them.
    // A file that cannot even be read is left in the scan: dropping it would
    // silently shrink the evidence `lean` decides on, and the read below
    // then fails inside the caller's handled `Analysis error:` path instead
    // of throwing from here, before anything has been printed.
    files.removeWhere((file) {
      if (file.split(Platform.pathSeparator).contains('_br_')) return true;
      final String head;
      try {
        head = _readHeader(file);
      } on FileSystemException {
        return false;
      }
      final stripped = _stripLeadingTrivia(head);
      // Skip GENERATED `part of` files only. A hand-written part holding
      // real models is scanned and migrated, not skipped (issue #1459) —
      // the old blanket `part of` skip dropped it.
      if (!_partOfPattern.hasMatch(stripped)) return false;
      // The banner lives in the raw header (it is leading trivia), so it is
      // matched against `head`, not the stripped form.
      return _generatedMarker.hasMatch(head);
    });
    return files.toSet().toList()..sort();
  }

  /// Reads at most [_headerProbeBytes] from the start of [path].
  String _readHeader(String path) {
    final raf = File(path).openSync();
    try {
      final bytes = raf.readSync(_headerProbeBytes);
      // The cap can cut a multi-byte character in half: malformed trailing
      // bytes are expected and must not turn into an exception.
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      raf.closeSync();
    }
  }

  /// Drops leading whitespace and comments (line, doc, and nested block) so a
  /// license header or a `// @dart=` line cannot hide the first directive.
  ///
  /// Returns the empty string when the cap cut the header inside trivia: the
  /// caller then keeps the file, the conservative direction.
  String _stripLeadingTrivia(String source) {
    var i = 0;
    while (i < source.length) {
      if (source.startsWith('//', i)) {
        final newline = source.indexOf('\n', i);
        if (newline < 0) return '';
        i = newline + 1;
      } else if (source.startsWith('/*', i)) {
        var depth = 1;
        i += 2;
        while (i < source.length && depth > 0) {
          if (source.startsWith('/*', i)) {
            depth++;
            i += 2;
          } else if (source.startsWith('*/', i)) {
            depth--;
            i += 2;
          } else {
            i++;
          }
        }
        if (depth > 0) return '';
      } else if (_isWhitespace(source.codeUnitAt(i))) {
        i++;
      } else {
        break;
      }
    }
    return source.substring(i);
  }

  static bool _isWhitespace(int codeUnit) =>
      codeUnit == 0x20 || // space
      codeUnit == 0x09 || // tab
      codeUnit == 0x0A || // line feed
      codeUnit == 0x0D; // carriage return

  /// Writes [contents] beside [file] as a temp file and returns the pair a
  /// later rename completes.
  ///
  /// The destination is resolved first: a symlinked target is written through
  /// (the link stays a link) instead of being replaced by the rename. The
  /// original's permission bits are restored on the temp file before the
  /// rename, because a rename swaps the inode and the temp would otherwise
  /// carry `0666 & ~umask` (a `0600` source silently widening to `0644`).
  /// Ownership and ACLs/xattrs cannot be restored without privileges.
  ({File temp, File target}) _prepareTemp(File file, String contents) {
    final target = File(file.resolveSymbolicLinksSync());
    final originalMode = target.existsSync()
        ? target.statSync().mode & 0xFFF
        : null;
    final temp = File(
      p.join(
        target.parent.path,
        '.${p.basename(target.path)}.$pid.'
        '${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    try {
      temp.writeAsStringSync(contents, flush: true);
      if (originalMode != null && !Platform.isWindows) {
        Process.runSync('chmod', [originalMode.toRadixString(8), temp.path]);
      }
    } on FileSystemException {
      if (temp.existsSync()) {
        try {
          temp.deleteSync();
        } on FileSystemException {
          // Best effort: the original file is untouched either way.
        }
      }
      rethrow;
    }
    return (temp: temp, target: target);
  }
}
