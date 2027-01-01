part of '../shared_part_builder.dart';

/// Upper bound on grouped parts one build emits, and the number of
/// `.zorphy.partN.dart` outputs declared in `build.yaml` `build_extensions`.
/// build_runner's `build_extensions` is static while the part count is
/// input-dependent, so the grouped writes are declared up to this bound and a
/// larger plan fails closed before writing (build_runner would otherwise throw
/// UnexpectedOutputException on an undeclared output). 64 parts x ~4000 lines
/// is far beyond any zorphy library's generated output at any sane threshold.
const int kMaxGroupedParts = 64;

final class _CachedIr {
  const _CachedIr(this.ir, this.libraries);

  final PolymorphicIr ir;
  final List<LibraryElement> libraries;
}

class _ZorphySharedPartBuilder extends Builder {
  /// The plugin pipeline wired into every composed part (#1461), or `null`
  /// for the plain emission (the default — `zorphyBuilder`).
  final PluginRegistry? registry;

  /// Max lines per grouped part / the split trigger; `<= 0` disables grouping
  /// and always writes the single colocated part (issue #1729). Resolved from
  /// the builder options by `zorphySharedPartBuilder`.
  final int groupedPartThreshold;

  _ZorphySharedPartBuilder({
    this.registry,
    this.groupedPartThreshold = kDefaultGroupedPartThreshold,
  });

  /// The build_runner outputs this builder can write: the single colocated
  /// `.zorphy.dart` plus the grouped `.zorphy.partN.dart` up to
  /// [kMaxGroupedParts]. Every grouped write must be a declared output —
  /// build_runner throws `UnexpectedOutputException` otherwise (the unit-test
  /// `CapturingBuildStep` stub does not enforce it, which is why the bug
  /// hid from the unit suite). `build.yaml` declares the same list.
  @override
  Map<String, List<String>> get buildExtensions => {
    '.dart': [
      '.zorphy.dart',
      for (var i = 1; i <= kMaxGroupedParts; i++) '.zorphy.part$i.dart',
    ],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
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

  static Expando<Map<String, _PkgGraph>> _packageGraphCache = Expando();

  // Insertion-ordered (map literal) so overflow evicts the OLDEST entry via
  // keys.first instead of clearing the whole cache (#1592).
  static final Map<String, _CachedIr> _irCache = {};
  static final Map<String, ArchetypeLibraryIr> _libraryIrCache = {};
  static Object? _irCacheKey;

  @visibleForTesting
  static int irCacheLimit = 128;
  @visibleForTesting
  static int libraryIrCacheLimit = 512;
}

extension _ZorphySharedPartBuilderBuild on _ZorphySharedPartBuilder {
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
    // #1587: keep the resolved AST so the part-directive check reuses the
    // already-parsed directives instead of re-reading the source from disk.
    CompilationUnit? compilationUnit;
    try {
      compilationUnit = await buildStep.resolver.compilationUnitFor(
        buildStep.inputId,
      );
    } on UnsupportedError catch (_) {
      // UnimplementedError is a subtype of UnsupportedError, so this covers a
      // resolver with no AST inspection (e.g. an emitter-smoke stub) — there
      // is no AST to reuse. Any other error from resolving the unit
      // propagates (fail loudly).
      compilationUnit = null;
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
    // The single colocated part — today's exact output; when no sealed family
    // exceeds the grouped-part threshold this is written byte-for-byte as-is
    // (issue #1729 AC2) and is also the surface the grouped parts partition.
    final singleSource = _format(
      '$partOf${_withLintHeader(output)}',
      languageVersion: languageVersion,
      trailingCommas: trailingCommas,
    );

    if (groupedPartThreshold <= 0) {
      // Grouping disabled: today's single-part behavior, byte-identical.
      await _validatePartDirective(
        buildStep,
        outputId,
        compilationUnit,
        inputUri,
        expectedPartUri,
      );
      await buildStep.writeAsString(outputId, singleSource);
      return;
    }

    // #1729: split the composed part into grouped per-family files when a
    // sealed family exceeds the threshold. The plan slices the exact single
    // output assembled above, so partitioning cannot change the surface.
    final localNodes = resolvedIr.nodes.values
        .where((node) => localNames.contains(node.qualifiedName))
        .toList();
    final plan = planGroupedParts(
      formattedSingleOutput: singleSource,
      localNodes: localNodes,
      // Reserve the per-part header so the assembled, re-formatted part file
      // stays within the configured cap (#1729).
      threshold: groupedPartThreshold - kGroupedPartHeaderReserveLines < 1
          ? 1
          : groupedPartThreshold - kGroupedPartHeaderReserveLines,
    );
    if (!plan.isSplit) {
      // No family over the cap: today's single colocated part, unchanged.
      await _validatePartDirective(
        buildStep,
        outputId,
        compilationUnit,
        inputUri,
        expectedPartUri,
      );
      await buildStep.writeAsString(outputId, singleSource);
      return;
    }

    // build_runner's build_extensions is static, so the grouped writes are
    // declared up to kMaxGroupedParts; a plan beyond that bound fails closed
    // instead of writing an undeclared output (build_runner would throw
    // UnexpectedOutputException).
    if (plan.parts.length > kMaxGroupedParts) {
      throw InvalidGenerationSourceError(
        'The grouped plan for ${inputUri.path} needs ${plan.parts.length} parts, '
        'above the build_runner-declared maximum of $kMaxGroupedParts. '
        'Raise `grouped_part_threshold` (fewer, larger parts) or raise '
        'kMaxGroupedParts in builder_core_build.dart.',
      );
    }

    // Grouped: the library must declare every emitted part; an un-migrated
    // library (still only the single directive) fails closed with guidance
    // rather than emitting orphans (issue #1729 AC1 + the #1490 no-orphan
    // guard).
    final baseName = libraryFileName.substring(
      0,
      libraryFileName.lastIndexOf('.'),
    );
    final partUris = [
      for (final part in plan.parts) '$baseName.zorphy.part${part.index}.dart',
    ];
    await _validateGroupedPartDirectives(
      buildStep,
      partUris,
      compilationUnit,
      inputUri,
    );
    for (final part in plan.parts) {
      final partFileName = '$baseName.zorphy.part${part.index}.dart';
      final partId = AssetId(
        buildStep.inputId.package,
        p.join(p.dirname(buildStep.inputId.path), partFileName),
      );
      final partSource = _format(
        '$partOf${_withLintHeader(part.declarations)}',
        languageVersion: languageVersion,
        trailingCommas: trailingCommas,
      );
      await buildStep.writeAsString(partId, partSource);
    }
  }

  /// Ensures the input library declares a part directive for [outputId],
  /// reusing the already-parsed AST when one is available. #1587: when
  /// [compilationUnit] is present the directives are read from the AST (each
  /// part URI resolved against [inputUri] and compared to [expectedPartUri])
  /// and the source is NEVER re-read from disk — a missing part throws, since
  /// an emitted part that nothing imports would be an orphan. Only when no AST
  /// is available (a resolver stub that cannot expose the compilation unit)
  /// does it fall back to reading the source and logging a warning, so the
  /// no-AST harness path keeps its old behavior. Fails a build (rather than
  /// warning) on the AST path so the strict wiring guarantee from #1439 holds.
  Future<void> _validatePartDirective(
    BuildStep buildStep,
    AssetId outputId,
    CompilationUnit? compilationUnit,
    Uri inputUri,
    Uri expectedPartUri,
  ) async {
    final generatedName = outputId.pathSegments.last;
    final libraryFileName = buildStep.inputId.pathSegments.last;
    if (compilationUnit != null) {
      for (final directive in compilationUnit.directives) {
        final uriString = directive is PartDirective
            ? directive.uri.stringValue
            : null;
        if (uriString != null &&
            inputUri.resolve(uriString) == expectedPartUri) {
          return; // declared in the parsed AST — no disk read
        }
      }
      throw InvalidGenerationSourceError(
        'Library $libraryFileName is built by zorphy but does not declare '
        "'part $generatedName;' --> fix: add the part directive to the "
        'library and re-run build_runner.',
      );
    }
    // No AST available: fall back to reading the source (nothing parsed to
    // reuse) and warn if the part directive is absent.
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

  /// Requires the library to declare every URI in [partUris] (the grouped parts
  /// this build is about to write). With an AST a missing directive throws —
  /// fail closed with migration guidance, since an emitted part nothing imports
  /// is the #1490 orphan. Without one (a resolver stub) it falls back to reading
  /// the source and warns, keeping the no-AST harness path non-throwing.
  Future<void> _validateGroupedPartDirectives(
    BuildStep buildStep,
    List<String> partUris,
    CompilationUnit? compilationUnit,
    Uri inputUri,
  ) async {
    final expectedPaths = {for (final uri in partUris) Uri.parse(uri).path};
    if (compilationUnit != null) {
      final declaredPaths = <String>{
        for (final directive in compilationUnit.directives)
          if (directive is PartDirective && directive.uri.stringValue != null)
            Uri.parse(directive.uri.stringValue!).path,
      };
      final missing = [
        for (final path in expectedPaths)
          if (!declaredPaths.contains(path)) path,
      ];
      if (missing.isNotEmpty) {
        throw InvalidGenerationSourceError(
          'Library ${inputUri.path} is built by zorphy with grouped parts but '
          'does not declare ${missing.join(', ')}. '
          'Add the grouped part directives to the library — replace the single '
          "'part <library>.zorphy.dart'; with one "
          "'part <library>.zorphy.partN.dart'; per emitted part — or lower/"
          'disable the split with the `grouped_part_threshold` builder option.',
        );
      }
      return;
    }
    // No AST available (harness stub): fall back to reading the source and
    // warn, so the no-AST path keeps its old non-throwing behavior.
    String source;
    try {
      source = await buildStep.readAsString(buildStep.inputId);
    } on Object catch (_) {
      return;
    }
    if (source.isEmpty) return;
    final missing = [
      for (final uri in partUris)
        if (!RegExp("part\\s+['\"]${RegExp.escape(uri)}['\"]").hasMatch(source))
          uri,
    ];
    if (missing.isNotEmpty) {
      log.warning(
        'zorphy: library does not declare grouped part(s) '
        '${missing.join(', ')}; the emitted parts may be orphans and not included.',
      );
    }
  }

  @visibleForTesting
  Future<PolymorphicIr> resolveWithCache(
    BuildStep buildStep,
    List<LibraryElement> libraries,
    LibraryElement root,
  ) async {
    final Object session = root.session;
    if (!_BuilderCoreSupport._cacheValidFor(
      session,
      root,
      _ZorphySharedPartBuilder._irCacheKey,
    )) {
      _ZorphySharedPartBuilder._irCacheKey = session;
      _ZorphySharedPartBuilder._irCache.clear();
      _ZorphySharedPartBuilder._libraryIrCache.clear();
    }

    final libraryKeys = <String, LibraryElement>{};
    final key = await _closureDigestKey(buildStep, libraries, libraryKeys);
    if (key != null) {
      final cached = _ZorphySharedPartBuilder._irCache[key];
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
      while (_ZorphySharedPartBuilder._irCache.length >=
          _ZorphySharedPartBuilder.irCacheLimit) {
        // Bounded FIFO eviction: drop the oldest entry until under the bound,
        // keep the rest (#1592).
        _ZorphySharedPartBuilder._irCache.remove(
          _ZorphySharedPartBuilder._irCache.keys.first,
        );
      }
      _ZorphySharedPartBuilder._irCache[key] = _CachedIr(
        ir,
        List.unmodifiable(libraries),
      );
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
      final cached = _ZorphySharedPartBuilder._libraryIrCache[entry.key];
      if (cached != null && identical(cached.library, entry.value)) {
        parsed[entry.value] = cached;
        continue;
      }
      final value = ArchetypeParser.parseLibrary(entry.value);
      while (_ZorphySharedPartBuilder._libraryIrCache.length >=
          _ZorphySharedPartBuilder.libraryIrCacheLimit) {
        // Bounded FIFO eviction: drop the oldest entry until under the bound,
        // keep the rest (#1592).
        _ZorphySharedPartBuilder._libraryIrCache.remove(
          _ZorphySharedPartBuilder._libraryIrCache.keys.first,
        );
      }
      _ZorphySharedPartBuilder._libraryIrCache[entry.key] = value;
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
