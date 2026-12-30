part of '../shared_part_builder.dart';

class _BuilderCoreSupport {
  /// Whether the retained entries belong to [root] under [session].
  ///
  /// The analysis session identifies the analyzer state; when a root exposes
  /// none, the root library itself is the identity.
  static bool _cacheValidFor(
    Object? session,
    LibraryElement root,
    Object? previous,
  ) {
    // The retained entry is keyed by the analysis SESSION when the root
    // exposes one, and by the root library itself otherwise. Comparing one
    // `retained` value keeps the comparison single-sited: `identical(a, b)`'s
    // argument swap is behaviorally identical (identical is symmetric), an
    // equivalent mutant no test can kill, so the source is written so that
    // rule has nothing to rewrite.
    final Object retained = session ?? root;
    return retained == previous;
  }

  static bool _isGeneratedPart(String path) {
    final base = path.split('/').last;
    return base.endsWith('.zorphy.dart') ||
        base.endsWith('.g.dart') ||
        base.endsWith('.freezed.dart') ||
        base.endsWith('.mocks.dart') ||
        base.endsWith('.part.dart') ||
        base.endsWith('.gr.dart') ||
        base.endsWith('.gen.dart');
  }

  /// The filesystem root of [packageName], read from the nearest
  /// `.dart_tool/package_config.json` walking up from the build working
  /// directory (#1383).
  ///
  /// In a build a library's/source's uri is a `package:` URI, not a file URI,
  /// so the root cannot be derived from a source uri; the package config maps
  /// the package name to its root. Walking up handles both a standalone
  /// package (cwd = package root) and a workspace-root config.
  /// The filesystem root of [packageName] as a PATH, from the build's own
  /// package config (preferred — cwd-independent) or a walk-up from the working
  /// directory. Returns null when unresolvable; the caller then degrades to the
  /// closure-only build.
  ///
  /// #1439: this replaces the old `_packageRootFromConfig` /
  /// `_onDiskPackageRoot` / `_resolveRootUri` trio, which each walked up with a
  /// different depth and read `.path` off a `Uri` (mangling Windows `/C:/...`
  /// and leaving `%20`-encoded spaces). One resolution here, via
  /// `Uri.toFilePath()`, treating a URI as a filesystem path only when it is
  /// `file:` — an `asset:` root is not a directory — and normalizing the
  /// trailing slash so lib-relative AssetIds are exact.
  static Future<String?> _packageRoot(
    BuildStep buildStep,
    String packageName,
  ) async {
    Future<String?> fromConfig(PackageConfig cfg) async {
      for (final package in cfg.packages) {
        if (package.name != packageName) continue;
        final root = package.root;
        if (root.scheme != 'file') continue; // asset:/other roots aren't dirs
        final path = root.toFilePath().replaceAll(RegExp(r'/+$'), '');
        if (Directory('$path/lib').existsSync()) return path;
      }
      return null;
    }

    final fromBuild = await fromConfig(await buildStep.packageConfig);
    if (fromBuild != null) return fromBuild;

    // Walk-up fallback for standalone builds / fixtures the build config omits.
    var dir = Directory.current;
    while (true) {
      final configFile = File('${dir.path}/.dart_tool/package_config.json');
      if (configFile.existsSync()) {
        try {
          final decoded =
              jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
          for (final raw
              in (decoded['packages'] as List<dynamic>? ?? const [])) {
            final entry = raw as Map<String, dynamic>;
            if (entry['name'] != packageName) continue;
            final rootUri = entry['rootUri'];
            if (rootUri is! String) continue;
            // rootUri is relative to the .dart_tool/ dir holding the config;
            // the trailing slash makes it resolve as a directory, and the
            // trailing slash is stripped from the result below.
            final base = Uri.file('${dir.path}/.dart_tool/');
            for (final root in <Uri>[
              base.resolveUri(Uri.parse(rootUri)),
              Uri.file(dir.path).resolveUri(Uri.parse(rootUri)),
            ]) {
              if (root.scheme != 'file') continue;
              final path = root.toFilePath().replaceAll(RegExp(r'/+$'), '');
              if (Directory('$path/lib').existsSync()) return path;
            }
          }
        } on Object catch (_) {
          // A config that will not resolve is skipped, not fatal.
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break; // reached the filesystem root
      dir = parent;
    }
    return null;
  }

  /// Resolves the library for a lib-relative [rel], trying the lib-relative
  /// asset id and the package-root-prefixed form, returning null when neither
  /// resolves (#1383). Build_runner asset-id conventions for
  /// `Resolver.libraryFor` have varied, so both forms are attempted and the
  /// failure is printed for diagnosis.
  static Future<LibraryElement?> _resolveLibrary(
    Resolver resolver,
    String packageName,
    String rel,
  ) async {
    for (final path in <String>[rel, 'lib/$rel']) {
      try {
        return await resolver.libraryFor(AssetId(packageName, path));
      } on Object catch (_) {
        // Try the other asset-id form; fall through to null when neither
        // resolves (the library is skipped from the graph).
      }
    }
    return null;
  }

  /// POSIX-ifies the path from [libDirPath] to [entityPath] (#1567).
  ///
  /// The old `p.posix.relative` forced POSIX interpretation, so Windows `\`
  /// separators were read as literal characters and the `AssetId` was wrong.
  /// Resolve with the style the paths actually carry (windows-style when they
  /// contain `\`, else the OS default) and re-emit POSIX `/`. On Windows this
  /// is the prescribed `p.posix.joinAll(p.split(p.relative(...)))`; the explicit
  /// style selection keeps the Windows branch correct and testable on a POSIX
  /// host, where the real filesystem never yields a `\` separator.
  static String _posixRelative(String entityPath, String libDirPath) {
    final windowsStyle = entityPath.contains(r'\') || libDirPath.contains(r'\');
    final ctx = windowsStyle ? p.windows : p.context;
    return p.posix.joinAll(
      ctx.split(ctx.relative(entityPath, from: libDirPath)),
    );
  }

  /// Enumerates `lib/` (generated parts filtered) and builds the reverse
  /// import/export edges. Returns an empty graph when the package root has no
  /// readable `lib/` (never null — the graph is non-nullable by contract).
  static Future<_PkgGraph> _enumerateLibGraph(
    BuildStep buildStep,
    String packageName,
    String rootPath,
  ) async {
    final resolver = buildStep.resolver;
    final libraries = <LibraryElement>[];
    final byUri = <String, LibraryElement>{};
    final byFileUri = <String, LibraryElement>{};
    final importers = <LibraryElement, List<LibraryElement>>{};
    final exporters = <LibraryElement, List<LibraryElement>>{};
    final libDir = Directory('$rootPath/lib');
    if (!libDir.existsSync()) return _PkgGraph(libraries, importers, exporters);
    final entities = libDir.listSync(recursive: true)
      ..sort(
        (a, b) => _BuilderCoreSupport._posixRelative(
          a.path,
          libDir.path,
        ).compareTo(_BuilderCoreSupport._posixRelative(b.path, libDir.path)),
      );
    for (final entity in entities) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (_BuilderCoreSupport._isGeneratedPart(entity.path)) continue;
      // #1567: POSIX-relative via the path's own separator style (see
      // _posixRelative) — not a forced-POSIX p.posix.relative, which read `\`
      // as a literal character on Windows. Sorted by the same POSIX relative
      // path so the graph order is deterministic and OS-independent.
      final rel = _BuilderCoreSupport._posixRelative(entity.path, libDir.path);
      final lib = await _BuilderCoreSupport._resolveLibrary(
        resolver,
        packageName,
        rel,
      );
      if (lib == null) continue;
      libraries.add(lib);
      byUri[lib.uri.toString()] = lib;
      // A relative import resolves to a file: uri, not the package: uri the
      // enumeration keys on, so index both forms and match either (#1383).
      byFileUri[lib.firstFragment.source.uri.toString()] = lib;
      importers[lib] = <LibraryElement>[];
    }
    _BuilderCoreSupport._buildEdges(
      libraries,
      byUri,
      byFileUri,
      importers,
      exporters,
    );
    return _PkgGraph(libraries, importers, exporters);
  }

  /// Adds [inputLibrary] (outside `lib/`, e.g. a `test/` input) to [base] and
  /// recomputes the reverse edges over the enlarged set.
  static _PkgGraph _withLibrary(
    _PkgGraph base,
    LibraryElement inputLibrary,
    BuildStep buildStep,
    String packageName,
    String rootPath,
  ) {
    final libraries = <LibraryElement>[...base.libraries, inputLibrary];
    final byUri = <String, LibraryElement>{};
    final byFileUri = <String, LibraryElement>{};
    for (final lib in libraries) {
      byUri[lib.uri.toString()] = lib;
      byFileUri[lib.firstFragment.source.uri.toString()] = lib;
    }
    final importers = <LibraryElement, List<LibraryElement>>{};
    final exporters = <LibraryElement, List<LibraryElement>>{};
    _BuilderCoreSupport._buildEdges(
      libraries,
      byUri,
      byFileUri,
      importers,
      exporters,
    );
    return _PkgGraph(libraries, importers, exporters);
  }

  /// Builds reverse import/export edges (`importers[target] += importer`,
  /// `exporters[target] += exporter`) from the analyzer's resolved imports and
  /// exports — no URI string comparison, so the graph edges are scheme-correct
  /// by construction (#1439). Exports are recorded so the reverse closure can
  /// cross an export-only barrel (#1485).
  static void _buildEdges(
    List<LibraryElement> libraries,
    Map<String, LibraryElement> byUri,
    Map<String, LibraryElement> byFileUri,
    Map<LibraryElement, List<LibraryElement>> importers,
    Map<LibraryElement, List<LibraryElement>> exporters,
  ) {
    for (final lib in libraries) {
      importers.putIfAbsent(lib, () => <LibraryElement>[]);
      exporters.putIfAbsent(lib, () => <LibraryElement>[]);
      for (final fragment in lib.fragments) {
        for (final import in fragment.libraryImports) {
          final target = import.importedLibrary;
          if (target == null) continue;
          final targetLib =
              byUri[target.uri.toString()] ?? byFileUri[target.uri.toString()];
          if (targetLib != null) {
            importers.putIfAbsent(targetLib, () => <LibraryElement>[]).add(lib);
          }
        }
        for (final export in fragment.libraryExports) {
          final target = export.exportedLibrary;
          if (target == null) continue;
          final targetLib =
              byUri[target.uri.toString()] ?? byFileUri[target.uri.toString()];
          if (targetLib != null) {
            // [lib] re-exports [targetLib]; the reverse closure must cross this
            // edge so a child reached through an export-only barrel is found.
            exporters.putIfAbsent(targetLib, () => <LibraryElement>[]).add(lib);
          }
        }
      }
    }
  }

  /// The input library's hierarchy COMPONENT: the downstream closure plus every
  /// same-package library that (transitively) imports it, so the resolver sees
  /// ancestors and descendants and leaf-ness is correct (#1383). The downstream
  /// closure alone misses the libraries that declare subtypes of the input's
  /// classes (the reverse edge), wrongly marking them as final leaves.
  static List<LibraryElement> _hierarchyComponent(
    _PkgGraph graph,
    List<LibraryElement> downstream,
  ) {
    final included = <LibraryElement>{...downstream};
    final queue = <LibraryElement>[...downstream];
    while (queue.isNotEmpty) {
      final lib = queue.removeLast();
      // Both reverse edge directions: who imports [lib] AND who re-exports
      // [lib]. The export edge is what closes the barrel gap — a child that
      // reaches [lib] through an export-only barrel is found via the barrel
      // (#1485).
      for (final neighbor in <LibraryElement>[
        ...graph.importers[lib] ?? const <LibraryElement>[],
        ...graph.exporters[lib] ?? const <LibraryElement>[],
      ]) {
        if (included.add(neighbor)) queue.add(neighbor);
      }
    }
    return included.toList();
  }

  /// Logs a warning via `package:logging` when the input library's source does
  /// not declare a part directive for [outputId], i.e. the emitted part would
  /// be an orphan and not included by the input. #1439: the old code emitted
  /// the part without checking the wiring. Skips silently when the input source
  /// cannot be read (test harnesses), so it never fails a build or pollutes
  /// their logs.
  static Future<void> _validatePartDirective(
    BuildStep buildStep,
    AssetId outputId,
  ) async {
    final generatedName = outputId.pathSegments.last;
    String source;
    try {
      source = await buildStep.readAsString(buildStep.inputId);
    } on Object catch (_) {
      return;
    }
    if (source.isEmpty) return; // harness stub; nothing to check against
    final partDirective = RegExp(
      "part\\s+['\"][^'\"]*${RegExp.escape(generatedName)}[^'\"]*['\"]",
    );
    if (!partDirective.hasMatch(source)) {
      log.warning(
        'zorphy: input library does not declare a part for the generated '
        '$generatedName; the emitted part may be an orphan and not included.',
      );
    }
  }
}
