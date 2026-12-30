part of '../shared_part_builder.dart';

bool _isGeneratedPart(String path) {
  final base = path.split('/').last;
  return base.endsWith('.zorphy.dart') ||
      base.endsWith('.g.dart') ||
      base.endsWith('.freezed.dart') ||
      base.endsWith('.mocks.dart') ||
      base.endsWith('.part.dart') ||
      base.endsWith('.gr.dart') ||
      base.endsWith('.gen.dart');
}

/// Resolves the library for a lib-relative [rel], trying the lib-relative
/// asset id and the package-root-prefixed form, returning null when neither
/// resolves (#1383). Build_runner asset-id conventions for
/// `Resolver.libraryFor` have varied, so both forms are attempted and the
/// failure is printed for diagnosis.
Future<LibraryElement?> _resolveLibrary(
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

/// The input library's hierarchy COMPONENT: the downstream closure plus every
/// same-package library that (transitively) imports it, so the resolver sees
/// ancestors and descendants and leaf-ness is correct (#1383). The downstream
/// closure alone misses the libraries that declare subtypes of the input's
/// classes (the reverse edge), wrongly marking them as final leaves.
List<LibraryElement> _hierarchyComponent(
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

/// #1383: the input package's full library set plus reverse import edges,
/// enumerated once per (analysis session, package root) and cached.
class _PkgGraph {
  _PkgGraph(this.libraries, this.importers, this.exporters);
  final List<LibraryElement> libraries;

  /// Reverse import edges: importers[target] = same-package libraries importing target.
  final Map<LibraryElement, List<LibraryElement>> importers;

  /// Reverse export edges: exporters[target] = same-package libraries that
  /// re-export target. The hierarchy closure walks these too so a library
  /// reached only through an export-only barrel is not dropped (#1485).
  final Map<LibraryElement, List<LibraryElement>> exporters;
}

extension _ZorphySharedPartBuilderGraph on _ZorphySharedPartBuilder {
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
  Future<String?> _packageRoot(BuildStep buildStep, String packageName) async {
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

  /// The input package's library graph, enumerated ONCE per
  /// (session, package root): every non-generated `.dart` under `lib/` plus the
  /// input library when it lives outside `lib/` (a `test/`/`bin/` input), with
  /// reverse-import edges built from the analyzer's resolved imports (no URI
  /// string comparison — so the graph edges are scheme-correct by
  /// construction). Cached per (session, root).
  ///
  /// #1439: this unifies the old `_packageGraph` (#1383) and `_packageLibraries`
  /// (#1399) into ONE helper — the old two walked the package twice per build
  /// step, the second without generated-part filtering or caching. The input is
  /// added when it is outside `lib/` (the old `_packageLibraries` bailed entirely
  /// on non-`package:` URIs, silently dropping the #1399 fix for `test/`
  /// inputs).
  Future<_PkgGraph> _packageGraph(
    BuildStep buildStep,
    LibraryElement inputLibrary,
  ) async {
    final packageName = buildStep.inputId.package;
    final rootPath = (await _packageRoot(
      buildStep,
      packageName,
    ))?.replaceAll(RegExp(r'/+$'), '');
    if (rootPath == null) {
      // Unresolvable package root: degrade to the downstream-only closure.
      return _PkgGraph(const <LibraryElement>[], const {}, const {});
    }
    final perRoot =
        _ZorphySharedPartBuilder._packageGraphCache[inputLibrary.session] ??=
            <String, _PkgGraph>{};
    final cached = perRoot[rootPath];
    if (cached != null) return cached;
    final base = await _enumerateLibGraph(buildStep, packageName, rootPath);
    perRoot[rootPath] = base;
    // The input is normally under lib/ (in the cached graph). A test/ or bin/
    // input is not: add it to a per-call graph so its hierarchy still resolves.
    if (base.libraries.contains(inputLibrary)) return base;
    return _withLibrary(base, inputLibrary, buildStep, packageName, rootPath);
  }

  /// Enumerates `lib/` (generated parts filtered) and builds the reverse
  /// import/export edges. Returns an empty graph when the package root has no
  /// readable `lib/` (never null — the graph is non-nullable by contract).
  Future<_PkgGraph> _enumerateLibGraph(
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
      if (_isGeneratedPart(entity.path)) continue;
      // #1567: POSIX-relative via the path's own separator style (see
      // _BuilderCoreSupport._posixRelative) — not a forced-POSIX p.posix.relative,
      // which read `\` as a literal character on Windows. Sorted by the same
      // POSIX relative path so the graph order is deterministic and
      // OS-independent.
      final rel = _BuilderCoreSupport._posixRelative(entity.path, libDir.path);
      final lib = await _resolveLibrary(resolver, packageName, rel);
      if (lib == null) continue;
      libraries.add(lib);
      byUri[lib.uri.toString()] = lib;
      // A relative import resolves to a file: uri, not the package: uri the
      // enumeration keys on, so index both forms and match either (#1383).
      byFileUri[lib.firstFragment.source.uri.toString()] = lib;
      importers[lib] = <LibraryElement>[];
    }
    _buildEdges(libraries, byUri, byFileUri, importers, exporters);
    return _PkgGraph(libraries, importers, exporters);
  }

  /// Adds [inputLibrary] (outside `lib/`, e.g. a `test/` input) to [base] and
  /// recomputes the reverse edges over the enlarged set.
  _PkgGraph _withLibrary(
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
    _buildEdges(libraries, byUri, byFileUri, importers, exporters);
    return _PkgGraph(libraries, importers, exporters);
  }

  /// Builds reverse import/export edges (`importers[target] += importer`,
  /// `exporters[target] += exporter`) from the analyzer's resolved imports and
  /// exports — no URI string comparison, so the graph edges are scheme-correct
  /// by construction (#1439). Exports are recorded so the reverse closure can
  /// cross an export-only barrel (#1485).
  void _buildEdges(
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

  /// The input library's same-package closure: [root] plus every library it
  /// (transitively) imports or re-exports within the same package.
  ///
  /// #1439: scheme-aware package identity. The old code compared
  /// `uri.pathSegments.first`, which for a `file:` URI is the first PATH
  /// segment (`'Users'` for `file:///Users/...`) — matching unrelated packages
  /// and dropping same-package `package:` imports. Now a `package:` target
  /// matches when its package segment equals [packageName] (from
  /// `buildStep.inputId.package`), and a `file:` target (a relative import) is
  /// same-package by construction.
  List<LibraryElement> _samePackageClosure(
    LibraryElement root,
    String packageName,
  ) {
    bool isSamePackage(LibraryElement lib) {
      final uri = lib.uri;
      if (uri.scheme == 'package') {
        return uri.pathSegments.isNotEmpty &&
            uri.pathSegments.first == packageName;
      }
      // A relative (file:) import stays within the importing package.
      return uri.scheme == 'file';
    }

    final seen = <LibraryElement>{root};
    final pending = <LibraryElement>[root];
    final result = <LibraryElement>[];

    while (pending.isNotEmpty) {
      final library = pending.removeLast();
      result.add(library);
      for (final fragment in library.fragments) {
        // Both edges: a type is nameable through an import OR an export
        // (a barrel library re-exports the declaring library), and leaving
        // exports out drops a sibling-declared wire type from the closure.
        // The edge is library-granular and deliberately ignores `show`/`hide`:
        // a hidden name is not the only name an export can carry, so dropping
        // the library would lose the names it does expose. The combinator
        // filter runs per NAME instead, in [visibleNodeNames].
        final reachable = <LibraryElement?>[
          for (final imported in fragment.libraryImports)
            imported.importedLibrary,
          for (final exported in fragment.libraryExports)
            exported.exportedLibrary,
        ];
        for (final target in reachable) {
          if (target == null) continue;
          if (!isSamePackage(target)) continue;
          if (seen.add(target)) pending.add(target);
        }
      }
    }
    return result;
  }

  // arrrrny/zorphy#1399: the forward import closure cannot reach a
  // cross-library CHILD (a child imports its parent; the parent does not
  // import the child), so a parent built from the closure alone is emitted
  // as a finalized leaf with no chaining constructor — invalid Dart 3 when
  // the child in another library extends it. Enumerate the whole package and
  // resolve it as ONE graph so the class emitter sees every child and can
  // choose a valid cross-library modifier. Every other emitter keeps the
  // forward-closure graph ([localIr]); only class emission uses this.
  /// The input library's topmost nodes in [ir]: the local nodes whose parent is
  /// declared outside the input library (or null), using [ir]'s node objects.
  /// Single implementation — the old inline copy in `_build` is gone (#1439).
  List<ZorphyNodeIr> _topmostLocalRoots(
    PolymorphicIr ir,
    LibraryElement inputLibrary,
  ) {
    final prefix = '${inputLibrary.uri.toString()}#';
    bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
    final roots = <ZorphyNodeIr>[];
    for (final root in ir.roots) {
      void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
        if (isLocal(node)) {
          if (parent == null || !isLocal(parent)) roots.add(node);
        }
        for (final child in node.directSubTypes) {
          collect(child, node);
        }
      }

      collect(root, null);
    }
    return roots;
  }
}
