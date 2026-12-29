part of '../shared_part_builder.dart';

final class _CachedIr {
  const _CachedIr(this.ir, this.libraries);

  final PolymorphicIr ir;
  final List<LibraryElement> libraries;
}

class _ZorphySharedPartBuilder extends Builder {
  @override
  Map<String, List<String>> get buildExtensions => const {
    '.dart': ['.zorphy.dart'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    // Route zorphy's `package:logging` diagnostics into the build log. With
    // hierarchical logging off (the default), a non-root logger publishes to
    // `Logger.root`, and build_runner only listens on its own `log` zone
    // logger — without this bridge the emitter/parser warnings would never
    // reach `zorphy build` output (#1276). Filtered to zorphy's own loggers so
    // the subscription cannot swallow another package's records, and
    // cancelled in `finally` so even a failing step leaves no listener behind.
    //
    // The forward is DEFERRED: `Logger.root` dispatches on a synchronous
    // broadcast controller, and build_runner's line-by-line display logs the
    // message back to `Logger.root` from inside that dispatch. Forwarding
    // inline would add to a firing controller and raise
    // `Cannot fire new event. Controller is already firing an event`
    // (review finding on #1276). The queued forwards are drained before the
    // step settles so no warning is dropped.
    final pendingForwards = <Future<void>>[];
    final logSubscription = Logger.root.onRecord
        .where((record) => record.loggerName.startsWith('zorphy.'))
        .listen((record) {
          pendingForwards.add(
            Future.microtask(
              () => log.log(
                record.level,
                record.message,
                record.error,
                record.stackTrace,
              ),
            ),
          );
        });
    try {
      await _build(buildStep);
    } finally {
      await logSubscription.cancel();
      await Future.wait(pendingForwards);
    }
  }

  // #1383: hierarchy-component helpers; _PkgGraph is top-level at the end of this file.

  static final Map<String, _PkgGraph> _packageGraphCache =
      <String, _PkgGraph>{};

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
    final cached = _packageGraphCache[cacheKey];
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
    _packageGraphCache[cacheKey] = graph;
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

  Future<void> _build(BuildStep buildStep) async {
    final resolver = buildStep.resolver;
    if (!await resolver.isLibrary(buildStep.inputId)) return;

    final inputLibrary = await resolver.libraryFor(
      buildStep.inputId,
      allowSyntaxErrors: true,
    );
    // #1383: resolve the hierarchy COMPONENT (downstream closure + reverse
    // import closure), not just the downstream closure — the latter misses the
    // libraries that declare subtypes of the input's classes, so a class with
    // cross-library children was wrongly emitted as a final leaf with no
    // unnamed constructor. The full component gives the resolver correct
    // leaf-ness while keeping the graph scoped to the input's hierarchy.
    final downstream = _samePackageClosure(inputLibrary);
    final graph = await _packageGraph(buildStep, inputLibrary);
    final libraries = _hierarchyComponent(graph, downstream);
    final ir = await resolveWithCache(buildStep, libraries, inputLibrary);
    if (ir.hasErrors) {
      throw InvalidGenerationSourceError(
        'Zorphy v3 archetype diagnostics:\n'
        '${ir.diagnostics.map((d) => d.render()).join('\n')}',
      );
    }
    // Each library emits ONLY the classes it declares: a base class belongs to
    // its own library's shared part, and the leaf in the importing library
    // extends it. Emitting the whole graph here would duplicate every
    // cross-library class into a second part — a duplicate-definition error.
    //
    // A cross-library leaf is NOT a graph root (the base is), so filtering the
    // roots alone would drop it. Walk every root's subtree, keep the nodes
    // declared in the input library, and re-root at the input library's
    // topmost kept node (the one whose parent is declared elsewhere) — the
    // composer then emits that node and its input-local descendants, with the
    // cross-library base already resolved into `superTypes` for the field
    // merge and the `extends` edge.
    final inputPrefix = '${inputLibrary.uri.toString()}#';
    bool isLocal(ZorphyNodeIr node) =>
        node.qualifiedName.startsWith(inputPrefix);
    final localRoots = <ZorphyNodeIr>[];
    for (final root in ir.roots) {
      void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
        if (isLocal(node)) {
          if (parent == null || !isLocal(parent)) localRoots.add(node);
        }
        // Always descend: a cross-library base is not local, but its local
        // leaf children are exactly what this library must emit.
        for (final child in node.directSubTypes) {
          collect(child, node);
        }
      }

      collect(root, null);
    }
    // The full graph stays in `nodes` so the leaf's field merge and `extends`
    // edge resolve against the base; only the locally-declared nodes are
    // emitted as top-level surfaces (issue #278).
    final localNames = <String>{
      for (final node in ir.nodes.values)
        if (isLocal(node)) node.qualifiedName,
    };
    final localIr = PolymorphicIr(
      nodes: ir.nodes,
      roots: localRoots,
      diagnostics: ir.diagnostics,
    );
    // Resolve the consumer's formatter policy from its package config BEFORE
    // composing, so the composer formats every fragment with the same
    // trailing-commas/language-version policy the whole part is formatted
    // with — the emitter must not hand the composer an automated form the
    // consumer's `trailing_commas: preserve` gate rewrites (#1372).
    final packageConfig = await buildStep.packageConfig;
    final languageVersion = languageVersionOf(packageConfig, buildStep.inputId);
    final trailingCommas = consumerTrailingCommas(
      packageConfig,
      buildStep.inputId,
      inputLibrary.uri,
    );
    final classIr = await _fullGraphLocalIr(
      buildStep,
      inputLibrary,
      localRoots,
    );
    final output = const ArchetypeComposer().compose(
      localIr,
      // #1399: the CLASS emitter gets the full same-package graph (with
      // cross-library children) so a parent extended from another library is
      // not emitted as a finalized leaf; every other emitter keeps the
      // forward-closure `localIr` and is unaffected. When the full graph is
      // unavailable (`classIr == null`) the class emitter falls back to
      // `localIr`, i.e. the pre-#1399 emission.
      classIr: classIr,
      onlyNodeQualNames: localNames,
      visibleMockContracts: visibleMockContracts(inputLibrary, ir),
      visibleNodeNames: visibleNodeNames(inputLibrary, ir),
      foreignMockContracts: foreignMockContracts(inputLibrary, localIr),
      trailingCommas: trailingCommas,
      languageVersion: canonicalFormatVersion(languageVersion),
    );
    if (output.isEmpty) return;

    // Emit one colocated part beside the input library, always named
    // `<library>.zorphy.dart` (arrrrny/zorphy#1019): Zorphy claims that
    // extension exclusively and leaves `.g.dart` to source_gen's combining
    // builder. This remains a plain `build_to: source` output, never an
    // `_br_/` mirror tree.
    final libraryFileName = buildStep.inputId.pathSegments.last;
    final outputId = buildStep.inputId.changeExtension('.zorphy.dart');

    // #1490: refuse to write an orphan part. A library zorphy builds must
    // declare `part '<library>.zorphy.dart';`; otherwise the emitted part is a
    // file nothing imports (never pulled into any compilation) — the silent
    // orphan this guards. The expected part URI is derived from the RESOLVED
    // input library URI so it is scheme/package-consistent. The declared part
    // directives are read from the RESOLVED COMPILATION UNIT (not a fragment):
    // the generated part may not exist yet on a first build (it is the output),
    // and analyzer 14.8.0's fragment API exposes no part URI (the DirectiveUri
    // is empty and LibraryFragment has no `uri`), so only the AST can read the
    // declared part regardless of whether the file exists.
    final expectedPartName = libraryFileName.replaceFirst(
      RegExp(r'\.dart$'),
      '.zorphy.dart',
    );
    final inputUri = inputLibrary.uri;
    final lastDot = inputUri.path.lastIndexOf('.');
    final expectedPartUri = lastDot < 0
        ? inputUri
        : inputUri.replace(
            path: '${inputUri.path.substring(0, lastDot)}.zorphy.dart',
          );
    // Reading the declared part URIs needs the AST. Real build_runner resolvers
    // implement `compilationUnitFor`; a stub that does not (e.g. the emitter
    // smoke in the downstream-compat gate) cannot inspect declarations at all,
    // so there is nothing to refuse — but we also must not crash on such a
    // resolver. Any other error from resolving the unit propagates (fail loudly).
    var declaresPart = false;
    var canInspect = false;
    try {
      final compilationUnit = await buildStep.resolver.compilationUnitFor(
        buildStep.inputId,
      );
      canInspect = true;
      for (final directive in compilationUnit.directives) {
        final uriString = directive is PartDirective
            ? directive.uri.stringValue
            : null;
        if (uriString != null &&
            inputUri.resolve(uriString) == expectedPartUri) {
          declaresPart = true;
          break;
        }
      }
    } on UnsupportedError catch (_) {
      // UnimplementedError is a subtype of UnsupportedError, so this covers a
      // resolver with no AST inspection (e.g. an emitter-smoke stub) — there
      // is nothing to refuse. Any other error from resolving the unit
      // propagates (fail loudly).
      canInspect = false;
    }
    if (canInspect && !declaresPart) {
      throw InvalidGenerationSourceError(
        'Library $libraryFileName is built by zorphy but does not declare '
        "'part $expectedPartName;' --> fix: add the part directive to the "
        'library and re-run build_runner.',
      );
    }

    // Pin the format width in the emitted file itself (#585). The builder
    // formats at the default width (80); a consumer whose formatter config
    // sets `page_width: 120` would otherwise re-wrap generated signatures on
    // its own `dart format`, re-opening the #584 diff. The `// dart format
    // width=80` marker is honored by BOTH this pass and the consumer's
    // `dart format`, so the two passes agree regardless of consumer config.
    final partOf = '// dart format width=80\npart of \'$libraryFileName\';\n\n';
    // Format the fully-assembled source before writing (#584). The composer
    // joins its individually-formatted fragments with a blank line and the
    // header above adds its own, so the raw assembly carries two blank lines
    // between top-level declarations and over-long literals the formatter
    // would wrap — a pure regeneration then shows a non-empty diff until the
    // consumer remembers `dart format`. One formatter pass here makes the
    // emitted part a fixed point of DartFormatter, so regeneration is a
    // byte-clean no-op and no consumer needs a post-generate format step.
    //
    // The language version is resolved from the consumer's package config
    // (#585): `dart format` does NOT default to latest — it reads the
    // `environment: sdk:` lower bound of the consumer's pubspec — so a
    // hardcoded latest would emit bytes the consumer's own `dart format`
    // re-formats. Falling back to latest only when the lookup fails mirrors
    // dart_style's own CLI resolution.
    final source = _format(
      '$partOf${_withLintHeader(output)}',
      languageVersion: languageVersion,
      trailingCommas: trailingCommas,
    );
    await buildStep.writeAsString(outputId, source);
  }

  List<LibraryElement> _samePackageClosure(LibraryElement root) {
    final rootPackage = root.uri.pathSegments.first;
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
          if (target.uri.pathSegments.first != rootPackage) continue;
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
  Future<PolymorphicIr?> _fullGraphLocalIr(
    BuildStep buildStep,
    LibraryElement inputLibrary,
    List<ZorphyNodeIr> closureLocalRoots,
  ) async {
    final fullLibraries = await _packageLibraries(buildStep, inputLibrary);
    // Enumeration failed (nothing beyond the input): fall back to the
    // closure graph so generation still works, just without the #1399 fix
    // for this build step.
    if (fullLibraries.length <= 1) return null;
    final fullIr = await resolveWithCache(
      buildStep,
      fullLibraries,
      inputLibrary,
    );
    // Re-root at the input library's topmost nodes USING THE FULL GRAPH's
    // node objects (with their real cross-library children); the closure
    // roots carry a pruned child list.
    final fullRoots = _topmostLocalRoots(fullIr, inputLibrary);
    if (fullRoots.isEmpty) return null;
    return PolymorphicIr(
      nodes: fullIr.nodes,
      roots: fullRoots,
      diagnostics: fullIr.diagnostics,
    );
  }

  /// Every library in [inputLibrary]'s package, resolved through the build
  /// resolver. The package root comes from the ON-DISK package_config.json
  /// (build_runner's in-memory config exposes asset URIs, not file paths, so
  /// the disk file is read for globbing). Returns just [inputLibrary] when
  /// enumeration is unavailable, which the caller treats as "degrade to the
  /// closure graph".
  Future<List<LibraryElement>> _packageLibraries(
    BuildStep buildStep,
    LibraryElement inputLibrary,
  ) async {
    final uriString = inputLibrary.uri.toString();
    if (!uriString.startsWith('package:')) {
      return <LibraryElement>[inputLibrary];
    }
    final packageName = uriString.substring(
      'package:'.length,
      uriString.indexOf('/', 'package:'.length),
    );
    final inputLibRelative = uriString.substring(
      uriString.indexOf('/', 'package:'.length) + 1,
    ); // e.g. lib/crosslib/base_shape.dart
    final packageRoot = _onDiskPackageRoot(packageName, inputLibRelative);
    if (packageRoot == null) return <LibraryElement>[inputLibrary];
    final discovered = <LibraryElement>{inputLibrary};
    final libDir = Directory('$packageRoot/lib');
    if (!libDir.existsSync()) return discovered.toList();
    final dartFiles = <String>[];
    void walk(String dir) {
      for (final entity in Directory(dir).listSync()) {
        if (entity is File && entity.path.endsWith('.dart')) {
          dartFiles.add(entity.path);
        } else if (entity is Directory) {
          walk(entity.path);
        }
      }
    }

    walk(libDir.path);
    for (final file in dartFiles) {
      final relative = file.substring(packageRoot.length + 1);
      try {
        final library = await buildStep.resolver.libraryFor(
          AssetId(packageName, relative),
        );
        discovered.add(library);
      } on Object catch (_) {
        // Not in this build step's asset graph — skip; the forward closure
        // still covers the import edge.
      }
    }
    return discovered.toList();
  }

  /// The on-disk package root (file path) for [packageName], read from the
  /// nearest `.dart_tool/package_config.json` walking up from the build root.
  /// The config's `rootUri` is relative to the `.dart_tool` dir that holds
  /// the config; the entry is accepted only when it resolves to a directory
  /// containing [inputLibRelative]. Returns null when no file-root entry is
  /// found (caller degrades to the closure graph).
  String? _onDiskPackageRoot(String packageName, String inputLibRelative) {
    var dir = Directory.current;
    for (var depth = 0; depth < 8; depth++) {
      final config = File('${dir.path}/.dart_tool/package_config.json');
      if (config.existsSync()) {
        try {
          final decoded =
              jsonDecode(config.readAsStringSync()) as Map<String, dynamic>;
          final packages = decoded['packages'] as List<dynamic>?;
          if (packages != null) {
            for (final raw in packages) {
              final entry = raw as Map<String, dynamic>;
              if (entry['name'] != packageName) continue;
              final rootUri = entry['rootUri'] as String?;
              if (rootUri == null) continue;
              final packageRoot = _resolveRootUri(rootUri, config.parent.path);
              if (packageRoot == null) continue;
              // The analyzer's library URI may omit the `lib/` prefix (build
              // assets), so accept either form when verifying the root holds
              // this library.
              if (File('$packageRoot/$inputLibRelative').existsSync() ||
                  File('$packageRoot/lib/$inputLibRelative').existsSync()) {
                return packageRoot;
              }
            }
          }
        } on Object catch (_) {
          // A config that will not resolve is skipped, not fatal.
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    return null;
  }

  /// Resolve a package_config `rootUri` to a filesystem path. `rootUri` is
  /// relative to the directory containing package_config.json (the `.dart_tool/`
  /// dir), not to the package root.
  String? _resolveRootUri(String rootUri, String configDir) {
    try {
      if (rootUri.startsWith('file:')) return Uri.parse(rootUri).toFilePath();
      // configDir is the directory CONTAINING package_config.json (.dart_tool/);
      // rootUri is relative to it. Uri.resolve treats the base's last segment
      // as a file, so a trailing slash makes .dart_tool count as a directory
      // and '../' climb to the package root instead of past it. The trailing
      // slash is an internal artifact of that resolution — strip it so the
      // result is a clean directory path.
      final resolved = Uri.file('$configDir/').resolve(rootUri).toFilePath();
      return resolved.replaceAll(RegExp(r'/+$'), '');
    } on Object catch (_) {
      return null;
    }
  }

  /// The input library's topmost nodes in [fullIr], using the full graph's
  /// node objects (with their real cross-library children).
  List<ZorphyNodeIr> _topmostLocalRoots(
    PolymorphicIr fullIr,
    LibraryElement inputLibrary,
  ) {
    final prefix = '${inputLibrary.uri.toString()}#';
    bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
    final roots = <ZorphyNodeIr>[];
    for (final root in fullIr.roots) {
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

  /// Final root graphs retained for incremental rebuilds.
  ///
  /// The cached [PolymorphicIr] graph is shared READ-ONLY across build steps:
  /// [build] wraps `ir.nodes` in a fresh `localIr` and never mutates the cached
  /// nodes or node map, so a future consumer must treat cached entries as
  /// immutable to avoid leaking mutations across libraries.
  static final Map<String, _CachedIr> _irCache = {};

  /// Parsed declarations reused across libraries that import the same base.
  static final Map<String, ArchetypeLibraryIr> _libraryIrCache = {};

  /// The session (or, sessionless, the root) the retained entries belong to.
  static Object? _irCacheKey;

  /// Bound retained graphs; clearing only sacrifices a cache hit.
  ///
  /// Test-visible: a unit test lowers a bound to drive the eviction branch
  /// without materializing 128 real resolutions.
  @visibleForTesting
  static int irCacheLimit = 128;
  @visibleForTesting
  static int libraryIrCacheLimit = 512;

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

  @visibleForTesting
  Future<PolymorphicIr> resolveWithCache(
    BuildStep buildStep,
    List<LibraryElement> libraries,
    LibraryElement root,
  ) async {
    final Object session = root.session;
    if (!_cacheValidFor(session, root, _irCacheKey)) {
      _irCacheKey = session;
      _irCache.clear();
      _libraryIrCache.clear();
    }

    final libraryKeys = <String, LibraryElement>{};
    final key = await _closureDigestKey(buildStep, libraries, libraryKeys);
    if (key != null) {
      final cached = _irCache[key];
      if (cached != null &&
          _sameLibraryIdentities(cached.libraries, libraries)) {
        return cached.ir;
      }
    }

    final parsed = key == null ? null : _parsedLibraries(libraryKeys);
    final ir = HierarchyResolver.resolveLibraries(
      libraries,
      parsedLibraries: parsed,
    );
    if (key != null) {
      if (_irCache.length >= irCacheLimit) _irCache.clear();
      _irCache[key] = _CachedIr(ir, List.unmodifiable(libraries));
    }
    return ir;
  }

  bool _sameLibraryIdentities(
    List<LibraryElement> cached,
    List<LibraryElement> current,
  ) {
    if (cached.length != current.length) return false;
    final identities = Set<LibraryElement>.identity()..addAll(cached);
    return current.every(identities.contains);
  }

  Map<LibraryElement, ArchetypeLibraryIr> _parsedLibraries(
    Map<String, LibraryElement> libraryKeys,
  ) {
    final parsed = <LibraryElement, ArchetypeLibraryIr>{};
    for (final entry in libraryKeys.entries) {
      final cached = _libraryIrCache[entry.key];
      if (cached != null && identical(cached.library, entry.value)) {
        parsed[entry.value] = cached;
        continue;
      }
      final value = ArchetypeParser.parseLibrary(entry.value);
      if (_libraryIrCache.length >= libraryIrCacheLimit) {
        _libraryIrCache.clear();
      }
      _libraryIrCache[entry.key] = value;
      parsed[entry.value] = value;
    }
    return parsed;
  }

  /// Digest key for the resolved same-package closure, or null if unavailable.
  Future<String?> _closureDigestKey(
    BuildStep buildStep,
    List<LibraryElement> libraries,
    Map<String, LibraryElement> libraryKeys,
  ) async {
    final resolver = buildStep.resolver;
    final parts = <String>[];

    for (final library in libraries) {
      final AssetId assetId;
      try {
        assetId = await resolver.assetIdForElement(library);
      } on Object {
        // An undigestable library disables caching for this call.
        return null;
      }
      final digest = await buildStep.digest(assetId);
      final key = '${assetId.path}=$digest';
      libraryKeys[key] = library;
      parts.add(key);
    }

    parts.sort();
    return parts.join('|');
  }
}

/// #1383: the input package's full library set plus reverse import edges,
/// enumerated once per (analysis session, package root) and cached.
class _PkgGraph {
  _PkgGraph(this.libraries, this.importers);
  final List<LibraryElement> libraries;

  /// Reverse edges: importers[target] = same-package libraries importing target.
  final Map<LibraryElement, List<LibraryElement>> importers;
}
