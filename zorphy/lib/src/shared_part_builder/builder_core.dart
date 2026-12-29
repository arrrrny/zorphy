part of '../shared_part_builder.dart';

final class _CachedIr {
  const _CachedIr(this.ir, this.libraries);

  final PolymorphicIr ir;
  final List<LibraryElement> libraries;
}

class _ZorphySharedPartBuilder extends Builder {
  /// The plugin pipeline wired into every composed part (#1461), or `null`
  /// for the plain emission (the default — `zorphyBuilder`).
  final PluginRegistry? registry;

  _ZorphySharedPartBuilder({this.registry});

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

  // #1438: keyed on the analysis SESSION object — `session.toString()` is a
  // constant ("Instance of 'AnalysisSessionImpl'"), so the old string key never
  // invalidated across sessions and leaked/stale. The value maps package root
  // -> graph, preserving the per-root dimension of the old key.
  static Expando<Map<String, _PkgGraph>> _packageGraphCache = Expando();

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
    final perRoot = _packageGraphCache[inputLibrary.session] ??=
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
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (_isGeneratedPart(entity.path)) continue;
      // #1439: POSIX-relative via p.posix.relative (not a raw OS-separator
      // substring) so AssetId paths are correct on Windows.
      final rel = p.posix.relative(entity.path, from: libDir.path);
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

  Future<void> _build(BuildStep buildStep) async {
    final resolver = buildStep.resolver;
    if (!await resolver.isLibrary(buildStep.inputId)) return;

    final inputLibrary = await resolver.libraryFor(
      buildStep.inputId,
      allowSyntaxErrors: true,
    );
    // #1383: resolve the hierarchy COMPONENT (downstream closure + reverse
    // import/export closure), not just the downstream closure — the latter misses the
    // libraries that declare subtypes of the input's classes, so a class with
    // cross-library children was wrongly emitted as a final leaf with no
    // unnamed constructor. The full component gives the resolver correct
    // leaf-ness while keeping the graph scoped to the input's hierarchy.
    // #1439: ONE package-graph enumeration (cached, generated-filtered) and ONE
    // IR resolution per build step. The hierarchy component (downstream closure
    // + reverse-import closure) already contains every cross-library child (the
    // reverse edge), so this single IR serves both emitters — the old code
    // resolved twice over two different walks (`_packageGraph` +
    // `_packageLibraries`) with the second without generated-part filtering.
    final downstream = _samePackageClosure(
      inputLibrary,
      buildStep.inputId.package,
    );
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
    // roots alone would drop it. Re-root at the input library's topmost kept
    // node (the one whose parent is declared elsewhere) — the composer then
    // emits that node and its input-local descendants, with the cross-library
    // base already resolved into `superTypes` for the field merge and the
    // `extends` edge. Deduped into _topmostLocalRoots (the old inline copy is
    // gone; #1439).
    final inputPrefix = '${inputLibrary.uri.toString()}#';
    bool isLocal(ZorphyNodeIr node) =>
        node.qualifiedName.startsWith(inputPrefix);
    final roots = _topmostLocalRoots(ir, inputLibrary);
    // The full graph stays in `nodes` so the leaf's field merge and `extends`
    // edge resolve against the base; only the locally-declared nodes are
    // emitted as top-level surfaces (issue #278).
    final localNames = <String>{
      for (final node in ir.nodes.values)
        if (isLocal(node)) node.qualifiedName,
    };
    // The single resolved IR, re-rooted at the input's topmost local nodes —
    // used for BOTH the local and class emission (the component carries every
    // cross-library child via the reverse closure, so no second resolution).
    final resolvedIr = PolymorphicIr(
      nodes: ir.nodes,
      roots: roots,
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
    final providedImportUris = registry == null
        ? null
        : <String>{
            for (final fragment in inputLibrary.fragments)
              for (final import in fragment.libraryImports)
                import.uri.toString(),
            for (final fragment in inputLibrary.fragments)
              for (final export in fragment.libraryExports)
                export.uri.toString(),
          };
    final output = ArchetypeComposer(registry: registry).compose(
      resolvedIr,
      // #1439: the CLASS emitter gets the same single IR (re-rooted above) —
      // the hierarchy component includes every cross-library child, so the
      // full-package re-resolution the old code did is gone.
      classIr: resolvedIr,
      onlyNodeQualNames: localNames,
      visibleMockContracts: visibleMockContracts(inputLibrary, ir),
      visibleNodeNames: visibleNodeNames(inputLibrary, ir),
      foreignMockContracts: foreignMockContracts(inputLibrary, resolvedIr),
      trailingCommas: trailingCommas,
      languageVersion: canonicalFormatVersion(languageVersion),
      providedImportUris: providedImportUris,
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
    // #1439: validate the generated part is wired into its input (the input
    // must declare `part '<generated>';`); log a warning via package:logging
    // if it is not (an orphan part would not be included). Skips silently when
    // the resolver cannot hand back the AST (test harnesses).
    await _validatePartDirective(buildStep, outputId);
    await buildStep.writeAsString(outputId, source);
  }

  /// Logs a warning via `package:logging` when the input library's source does
  /// not declare a part directive for [outputId], i.e. the emitted part would
  /// be an orphan and not included by the input. #1439: the old code emitted
  /// the part without checking the wiring. Skips silently when the input source
  /// cannot be read (test harnesses), so it never fails a build or pollutes
  /// their logs.
  Future<void> _validatePartDirective(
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
  _PkgGraph(this.libraries, this.importers, this.exporters);
  final List<LibraryElement> libraries;

  /// Reverse import edges: importers[target] = same-package libraries importing target.
  final Map<LibraryElement, List<LibraryElement>> importers;

  /// Reverse export edges: exporters[target] = same-package libraries that
  /// re-export target. The hierarchy closure walks these too so a library
  /// reached only through an export-only barrel is not dropped (#1485).
  final Map<LibraryElement, List<LibraryElement>> exporters;
}
