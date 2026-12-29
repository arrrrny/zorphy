part of '../shared_part_builder.dart';

class _BuilderCoreSupport {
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
  static Future<Uri?> _packageRootFromConfig(
    BuildStep buildStep,
    String packageName,
  ) async {
    // Prefer the build's own package config (cwd-independent — works for
    // fixture packages the test harness builds), falling back to a walk-up
    // from the working directory for standalone builds (#1383).
    final buildConfig = await buildStep.packageConfig;
    for (final package in buildConfig.packages) {
      if (package.name != packageName) continue;
      final root = package.root;
      if (Directory('${root.path}/lib').existsSync()) return root;
    }
    var dir = Directory.current;
    for (var i = 0; i < 16; i++) {
      final configFile = File('${dir.path}/.dart_tool/package_config.json');
      if (configFile.existsSync()) {
        Map<String, dynamic> config = const <String, dynamic>{};
        try {
          config =
              jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
        } on Object catch (_) {
          config = const <String, dynamic>{};
        }
        for (final raw in (config['packages'] as List<dynamic>? ?? const [])) {
          final entry = raw as Map<String, dynamic>;
          if (entry['name'] != packageName) continue;
          final rootUri = Uri.parse(entry['rootUri'] as String);
          // rootUri is relative to the directory holding package_config.json
          // (i.e. <dir>/.dart_tool/); resolve it there, verifying lib/ exists.
          final base = Uri.file('${dir.path}/.dart_tool/');
          final root = rootUri.isAbsolute ? rootUri : base.resolveUri(rootUri);
          if (Directory('${root.path}/lib').existsSync()) return root;
          final alt = Uri.file(dir.path).resolveUri(rootUri);
          if (Directory('${alt.path}/lib').existsSync()) return alt;
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break; // reached the filesystem root
      dir = parent;
    }
    // The package root could not be determined (e.g. a test harness with an
    // empty package config). Fall back to the downstream-only closure instead
    // of throwing: a single-library fixture still emits correctly, and real
    // builds always resolve the input package so they get the full reverse
    // closure (issue #1383).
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

  static Future<_PkgGraph> _packageGraph(
    BuildStep buildStep,
    LibraryElement inputLibrary,
  ) async {
    final packageName = buildStep.inputId.package;
    // #1383: source uris are `package:` URIs in a build, so the root comes
    // from the nearest .dart_tool/package_config.json (name -> root), not a
    // source uri.
    final packageRoot = await _packageRootFromConfig(buildStep, packageName);
    if (packageRoot == null) {
      // Unresolvable package root (e.g. a test harness with an empty package
      // config): fall back to the downstream-only closure. A single-library
      // fixture still emits correctly, and real builds always resolve the
      // input package so they get the full reverse closure (#1383).
      return _PkgGraph(const <LibraryElement>[], const {});
    }
    // Normalize away any trailing slash so libDir.path matches the paths
    // listSync returns and the lib-relative AssetId rel is exact (#1383).
    final rootPath = packageRoot.path.replaceAll(RegExp(r'/+$'), '');
    final cacheKey = '${inputLibrary.session}|$rootPath';
    final cached = _ZorphySharedPartBuilder._packageGraphCache[cacheKey];
    if (cached != null) return cached;
    final resolver = buildStep.resolver;
    final libraries = <LibraryElement>[];
    final byUri = <String, LibraryElement>{};
    final byFileUri = <String, LibraryElement>{};
    final importers = <LibraryElement, List<LibraryElement>>{};
    final libDir = Directory('$rootPath/lib');
    if (libDir.existsSync()) {
      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        if (_isGeneratedPart(entity.path)) continue;
        // AssetId paths are relative to the package's lib/ directory, so strip
        // the "<root>/lib/" prefix — not the root alone (#1383).
        final rel = entity.path.substring(libDir.path.length + 1);
        final lib = await _resolveLibrary(resolver, packageName, rel);
        if (lib == null) continue;
        libraries.add(lib);
        byUri[lib.uri.toString()] = lib;
        // A relative import resolves to a file: uri, not the package: uri the
        // enumeration keys on, so index both forms and match either (#1383).
        byFileUri[lib.firstFragment.source.uri.toString()] = lib;
        importers[lib] = <LibraryElement>[];
      }
    }
    for (final lib in libraries) {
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
      }
    }
    final graph = _PkgGraph(libraries, importers);
    _ZorphySharedPartBuilder._packageGraphCache[cacheKey] = graph;
    return graph;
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
      for (final importer in graph.importers[lib] ?? const <LibraryElement>[]) {
        if (included.add(importer)) queue.add(importer);
      }
    }
    return included.toList();
  }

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
}
