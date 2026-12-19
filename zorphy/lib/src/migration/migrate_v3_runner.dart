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
    final archetypeFacts = <String, ArchetypeFacts>{};
    for (final file in files) {
      final source = await File(file).readAsString();
      sources[file] = source;
      knownTypes.addAll(V3Codemod.zorphyTypesIn(source));
      knownEntityRoots.addAll(V3Codemod.entityRootsIn(source));
      inheritanceEdges.addAll(V3Codemod.inheritanceEdgesIn(source));
      archetypeFacts[file] = V3Codemod.archetypeFactsIn(source);
    }
    final visibleGeneratedTypes = _visibleGeneratedArchetypeTypes(
      archetypeFacts,
    );
    final codemod = V3Codemod(
      knownTypes: knownTypes,
      knownEntityRoots: knownEntityRoots,
      inheritanceEdges: inheritanceEdges,
    );

    final output = <String>[];
    final warnings = <String>[];
    final errors = <String>[];
    var changed = 0;

    // Transform every file first: a part's `json_annotation` import can only
    // be moved into its library once both sides are known (see
    // [V3Codemod.resolvePartImports]).
    final migratedSources = <String, String>{};
    for (final file in files) {
      final source = sources[file]!;
      for (final diagnostic in V3Codemod.subtypeDiagnosticsIn(
        source,
        visibleGeneratedTypes[file] ?? const <String>{},
      )) {
        warnings.add(
          'Warning: ${p.relative(file)}:${diagnostic.line}:'
          '${diagnostic.column}: ${diagnostic.message} '
          '(${diagnostic.remediation})',
        );
      }
      final migrated = codemod.transform(source, fileName: p.basename(file));
      if (migrated != source) migratedSources[file] = migrated;
    }
    final resolved = V3Codemod.resolvePartImports({
      for (final file in files) file: migratedSources[file] ?? sources[file]!,
    });

    for (final file in files) {
      final finalSource = resolved[file]!;
      if (finalSource == sources[file]) continue;
      changed++;
      if (apply) {
        await File(file).writeAsString(finalSource);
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

/// Generated archetype names each file can actually reference, keyed by the
/// absolute path keys of [facts].
///
/// The bare-name union of `V3Codemod.generatedArchetypeTypesIn` cannot tell
/// two same-named classes apart, so it warns on a subtype of an unrelated
/// `Response` (zorphy #1015 review). A file can only reference an archetype
/// declared in itself, in its library's parts, or in a file it reaches
/// through imports/exports; a local declaration shadows an imported name.
///
/// The emitted shape narrows it further:
/// * an archetype with an annotated subtype is emitted `sealed` at its root
///   and intermediates, so a subtype in the SAME library is legal;
/// * a `@ZorphyIntent` leaf is a plain concrete class, so any subtype of it
///   is legal.
/// A final polymorphic leaf still warns everywhere: `final` forbids even a
/// same-library subtype. Import prefixes, `show`/`hide` and `package:` URIs
/// are not modelled; within one library a bare name is a single binding.
Map<String, Set<String>> _visibleGeneratedArchetypeTypes(
  Map<String, ArchetypeFacts> facts,
) {
  final libraries = _LibraryGroups(facts.keys);
  for (final entry in facts.entries) {
    for (final uri in entry.value.partUris) {
      final target = _resolveDirectiveUri(entry.key, uri);
      if (target != null && facts.containsKey(target)) {
        libraries.union(entry.key, target);
      }
    }
  }

  final declaredByLibrary = <String, Set<String>>{};
  final generatedByLibrary = <String, Set<String>>{};
  for (final entry in facts.entries) {
    final library = libraries.find(entry.key);
    declaredByLibrary
        .putIfAbsent(library, () => <String>{})
        .addAll(entry.value.declaredTypes);
    generatedByLibrary
        .putIfAbsent(library, () => <String>{})
        .addAll(entry.value.generatedTypes);
  }
  final intentTypes = <String>{
    for (final value in facts.values) ...value.intentTypes,
  };
  final annotatedSupers = <String>{
    for (final value in facts.values) ...value.annotatedSuperTypes,
  };

  final visible = <String, Set<String>>{};
  for (final file in facts.keys) {
    final library = libraries.find(file);
    final local = declaredByLibrary[library] ?? const <String>{};
    final localGenerated = generatedByLibrary[library] ?? const <String>{};
    final names = <String>{};
    for (final other in _reachableFiles(file, facts, libraries)) {
      final otherFacts = facts[other]!;
      final sameLibrary = libraries.find(other) == library;
      for (final name in otherFacts.generatedTypes) {
        // An ordinary local declaration of the same name shadows the import.
        if (local.contains(name) && !localGenerated.contains(name)) continue;
        if (intentTypes.contains(name) && !annotatedSupers.contains(name)) {
          continue;
        }
        if (annotatedSupers.contains(name) && sameLibrary) continue;
        names.add(name);
      }
    }
    visible[file] = names;
  }
  return visible;
}

/// The files [file] can see: its library's files plus everything reachable
/// through their `import`/`export` directives (transitively).
Set<String> _reachableFiles(
  String file,
  Map<String, ArchetypeFacts> facts,
  _LibraryGroups libraries,
) {
  final reached = <String>{...libraries.membersOf(file)};
  final queue = <String>[...reached];
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    for (final uri in facts[current]!.importedUris) {
      final target = _resolveDirectiveUri(current, uri);
      if (target == null || !facts.containsKey(target)) continue;
      for (final candidate in <String>{
        target,
        ...libraries.membersOf(target),
      }) {
        if (reached.add(candidate)) queue.add(candidate);
      }
    }
  }
  return reached;
}

/// Resolves a directive URI against the directory of [fromFile].
///
/// Returns null for a URI with a scheme (`dart:`, `package:`): its target is
/// not a file of this tree.
String? _resolveDirectiveUri(String fromFile, String uri) {
  if (uri.contains(':')) return null;
  return p.normalize(p.join(p.dirname(fromFile), uri));
}

/// Union-find over the files of a migration tree: a library is one root.
class _LibraryGroups {
  final Map<String, String> _parent;

  _LibraryGroups(Iterable<String> files)
    : _parent = {for (final file in files) file: file};

  String find(String file) {
    var root = file;
    while (_parent[root] != root) {
      root = _parent[root]!;
    }
    var current = file;
    while (_parent[current] != current) {
      final next = _parent[current]!;
      _parent[current] = root;
      current = next;
    }
    return root;
  }

  void union(String a, String b) {
    final rootA = find(a);
    final rootB = find(b);
    if (rootA != rootB) _parent[rootB] = rootA;
  }

  Set<String> membersOf(String file) {
    final root = find(file);
    return {
      for (final candidate in _parent.keys)
        if (find(candidate) == root) candidate,
    };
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
    for (final entry in Directory(
      target,
    ).listSync(recursive: true, followLinks: false)) {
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
    for (final entry in Directory(
      target,
    ).listSync(recursive: true, followLinks: false)) {
      if (entry is File && entry.path.endsWith('.dart') && !skip(entry)) {
        files.add(entry.absolute.path);
      }
    }
  }
  return files.toList()..sort();
}
