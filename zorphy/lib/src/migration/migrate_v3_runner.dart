import 'dart:io';

import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;

import 'v3_codemod.dart';

/// Seam so the stale-part deletion failure path is reachable from pure Dart
/// tests (no portable chmod API exists to make a real delete fail).
@visibleForTesting
Future<void> Function(String path) deleteStalePart = (path) =>
    File(path).delete();

/// Result of one `migrate_v3` run.
class MigrateV3RunResult {
  final int exitCode;
  final String output;

  const MigrateV3RunResult({required this.exitCode, required this.output});
}

/// Shared implementation for the `migrate_v3` executable and MCP tool.
///
/// Both entry points run the same AST codemod and stale-part cleanup; neither
/// parses command-line arguments here.
class MigrateV3Runner {
  const MigrateV3Runner();

  Future<MigrateV3RunResult> run({
    required String target,
    bool apply = false,
  }) async {
    final files = _collectDartFiles(target);
    final staleParts = _collectStalePartFiles(target);
    if (files.isEmpty && staleParts.isEmpty) {
      return MigrateV3RunResult(
        exitCode: 2,
        output:
            'No Dart files found under $target '
            '(working directory: ${Directory.current.path}).',
      );
    }

    final sources = <String, String>{};
    final knownTypes = <String>{};
    final knownEntityRoots = <String>{};
    final inheritanceEdges = <String, List<String>>{};
    final generatedTypes = <String>{};
    for (final file in files) {
      final source = await File(file).readAsString();
      sources[file] = source;
      knownTypes.addAll(V3Codemod.zorphyTypesIn(source));
      knownEntityRoots.addAll(V3Codemod.entityRootsIn(source));
      inheritanceEdges.addAll(V3Codemod.inheritanceEdgesIn(source));
      generatedTypes.addAll(V3Codemod.generatedArchetypeTypesIn(source));
    }
    final codemod = V3Codemod(
      knownTypes: knownTypes,
      knownEntityRoots: knownEntityRoots,
      inheritanceEdges: inheritanceEdges,
    );

    final output = <String>[];
    final warnings = <String>[];
    final errors = <String>[];
    var changed = 0;
    for (final file in files) {
      final source = sources[file]!;
      for (final warning in V3Codemod.subtypeWarningsIn(
        source,
        generatedTypes,
      )) {
        warnings.add('Warning: ${p.relative(file)}: $warning');
      }
      final migrated = codemod.transform(source, fileName: p.basename(file));
      if (migrated == source) continue;
      changed++;
      if (apply) {
        await File(file).writeAsString(migrated);
      } else {
        output.add('would migrate: ${p.relative(file)}');
      }
    }

    if (staleParts.isNotEmpty) {
      if (apply) {
        var deleted = 0;
        for (final part in staleParts) {
          try {
            await deleteStalePart(part);
            deleted++;
          } on Object catch (error) {
            errors.add(
              'Warning: could not delete stale part ${p.relative(part)}: $error',
            );
          }
        }
        output.add('Deleted $deleted stale .zorphy.dart file(s).');
        if (deleted != staleParts.length) {
          errors.add(
            'Failed to delete ${staleParts.length - deleted} stale '
            '.zorphy.dart file(s) — see the warnings above.',
          );
        }
      } else {
        for (final part in staleParts) {
          output.add('would delete: ${p.relative(part)}');
        }
      }
    }

    if (changed == 0 && staleParts.isEmpty) {
      output.add('Nothing to migrate — no v2 constructs found.');
    } else if (changed > 0) {
      output.add(
        apply
            ? 'Migrated $changed file(s). Re-run build_runner to regenerate.'
            : 'Dry run — $changed file(s) would change. Re-run with --apply.',
      );
    }

    return MigrateV3RunResult(
      exitCode: errors.isEmpty ? 0 : 2,
      output: [...output, ...warnings, ...errors].join('\n'),
    );
  }
}

List<String> _collectStalePartFiles(String target) {
  final entity = FileSystemEntity.typeSync(target);
  final files = <String>{};
  bool stale(File file) =>
      file.path.endsWith('.zorphy.dart') &&
      !file.path
          .split(Platform.pathSeparator)
          .any((segment) => segment.startsWith('.') || segment == 'build');

  if (entity == FileSystemEntityType.file) {
    final file = File(target);
    if (stale(file)) files.add(file.absolute.path);
  } else if (entity == FileSystemEntityType.directory) {
    for (final entry in Directory(target).listSync(recursive: true)) {
      if (entry is File && stale(entry)) files.add(entry.absolute.path);
    }
  }
  return files.toList()..sort();
}

List<String> _collectDartFiles(String target) {
  final entity = FileSystemEntity.typeSync(target);
  final files = <String>{};
  bool skip(File file) =>
      file.path.endsWith('.zorphy.dart') ||
      file.path.endsWith('.zorphy2.dart') ||
      file.path.endsWith('.g.dart') ||
      file.path
          .split(Platform.pathSeparator)
          .any((segment) => segment.startsWith('.') || segment == 'build');

  if (entity == FileSystemEntityType.file) {
    final file = File(target);
    if (file.path.endsWith('.dart') && !skip(file)) {
      files.add(file.absolute.path);
    }
  } else if (entity == FileSystemEntityType.directory) {
    for (final entry in Directory(target).listSync(recursive: true)) {
      if (entry is File && entry.path.endsWith('.dart') && !skip(entry)) {
        files.add(entry.absolute.path);
      }
    }
  }
  return files.toList()..sort();
}
