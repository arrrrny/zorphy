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
    final rootPath = (await _BuilderCoreSupport._packageRoot(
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
    final base = await _BuilderCoreSupport._enumerateLibGraph(
      buildStep,
      packageName,
      rootPath,
    );
    perRoot[rootPath] = base;
    // The input is normally under lib/ (in the cached graph). A test/ or bin/
    // input is not: add it to a per-call graph so its hierarchy still resolves.
    if (base.libraries.contains(inputLibrary)) return base;
    return _BuilderCoreSupport._withLibrary(
      base,
      inputLibrary,
      buildStep,
      packageName,
      rootPath,
    );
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
    final libraries = _BuilderCoreSupport._hierarchyComponent(
      graph,
      downstream,
    );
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
    await _BuilderCoreSupport._validatePartDirective(buildStep, outputId);
    await buildStep.writeAsString(outputId, source);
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

  @visibleForTesting
  Future<PolymorphicIr> resolveWithCache(
    BuildStep buildStep,
    List<LibraryElement> libraries,
    LibraryElement root,
  ) async {
    final Object session = root.session;
    if (!_BuilderCoreSupport._cacheValidFor(session, root, _irCacheKey)) {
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
