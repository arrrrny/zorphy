part of '../shared_part_builder.dart';

/// build_runner option key (`zorphyBuilder`/`:zorphy`): max lines per emitted
/// grouped part file AND the split trigger — a sealed family whose generated
/// output exceeds it is emitted into grouped part files. `<= 0` disables
/// grouping and always writes the single colocated `<library>.zorphy.dart`.
/// See issue #1729.
const String kGroupedPartThresholdOption = 'grouped_part_threshold';

/// Default: a sealed archetype whose generated family exceeds 4000 lines is
/// split; smaller archetypes keep the single colocated part untouched (issue
/// #1729 AC2).
const int kDefaultGroupedPartThreshold = 4000;

/// Lines of per-part header (`// dart format width=80` + `part of …` + blank +
/// `// ignore_for_file: type=lint`) the packer reserves so the assembled,
/// re-formatted part file stays within the configured cap (issue #1729).
const int kGroupedPartHeaderReserveLines = 16;

/// One grouped part file's declarations (headerless — the builder adds the
/// `part of` header and the lint header). The slices are the exact formatted
/// declaration slices of the single-part output, so partitioning cannot change
/// the generated surface.
class GroupedPart {
  const GroupedPart(this.index, this.declarations);

  /// 1-based part index; the file is `<library>.zorphy.part<index>.dart`.
  final int index;

  /// The part's declarations, joined by blank lines, already formatted.
  final String declarations;
}

/// The split plan for one library's composed part.
class GroupedPartsPlan {
  const GroupedPartsPlan(this.parts);

  /// The grouped parts in emission order; one element means "no split"
  /// (the single colocated part is written instead, byte-identical).
  final List<GroupedPart> parts;

  bool get isSplit => parts.length > 1;
}

/// Reads `grouped_part_threshold` from builder options: absent → the default
/// (automatic splitting); a non-int throws (fail closed); `<= 0` disables
/// grouping. Recognised keys only — anything else is a caller error, not a
/// silent default.
int groupedPartThresholdFromOptions(BuilderOptions options) {
  final raw = options.config[kGroupedPartThresholdOption];
  if (raw == null) return kDefaultGroupedPartThreshold;
  final int value;
  if (raw is int) {
    value = raw;
  } else if (raw is String) {
    value =
        int.tryParse(raw.trim()) ??
        (throw ArgumentError.value(
          raw,
          kGroupedPartThresholdOption,
          'grouped_part_threshold must be an integer number of lines '
          '(use 0 or a negative number to disable grouping)',
        ));
  } else {
    throw ArgumentError.value(
      raw,
      kGroupedPartThresholdOption,
      'grouped_part_threshold must be an integer number of lines '
      '(use 0 or a negative number to disable grouping)',
    );
  }
  return value;
}

/// Plans the grouped-part split of an already-formatted single-part output.
///
/// The output is parsed and its top-level declarations sliced; each declaration
/// is assigned to its sealed-hierarchy family (through [localNodes] by generated
/// class name, with the emitter's per-node helper suffixes aliased back to their
/// node) or to a shared bucket for cross-cutting helpers. Buckets are packed
/// into parts of at most [threshold] lines, deterministic in emission order; a
/// single family over the cap is chunked across consecutive parts. When no
/// family exceeds the cap the plan holds one part and the caller writes the
/// single colocated part unchanged.
@visibleForTesting
GroupedPartsPlan planGroupedParts({
  required String formattedSingleOutput,
  required List<ZorphyNodeIr> localNodes,
  required int threshold,
}) {
  // Generated class name -> node, with the emitter's per-node helper suffixes
  // aliased to their node so helpers group with their family. An alias that is
  // itself another node's primary name does not steal that node's declaration.
  final byName = <String, ZorphyNodeIr>{};
  for (final node in localNodes) {
    byName.putIfAbsent(node.cleanName, () => node);
  }
  for (final node in localNodes) {
    for (final alias in _helperAliases(node.cleanName)) {
      if (byName.containsKey(alias)) continue;
      byName[alias] = node;
    }
  }

  final unit = parseString(content: formattedSingleOutput).unit;
  final families = <String, List<String>>{};
  final shared = <String>[];
  for (final declaration in unit.declarations) {
    final slice = formattedSingleOutput.substring(
      declaration.offset,
      declaration.end,
    );
    final node = _declarationName(declaration) == null
        ? null
        : byName[_declarationName(declaration)];
    if (node == null) {
      shared.add(slice);
    } else {
      (families[(node.root ?? node).cleanName] ??= <String>[]).add(slice);
    }
  }

  // Deterministic bucket order: shared first, then families by root name.
  final buckets = <List<String>>[
    if (shared.isNotEmpty) shared,
    for (final key in families.keys.toList()..sort()) families[key]!,
  ];

  // F1: the split trigger is a sealed FAMILY over the cap, not the total.
  // When no bucket exceeds it the plan holds ONE part (the whole output) and
  // the caller writes the single colocated part unchanged — never a grouped
  // split of a total that no single family crosses, which would fail closed on
  // an un-migrated library that previously emitted one part.
  final anyBucketOverCap = buckets.any(
    (bucket) => _lines(bucket.join('\n\n')) > threshold,
  );
  if (!anyBucketOverCap) {
    return GroupedPartsPlan([GroupedPart(1, buckets.join('\n\n'))]);
  }

  final parts = <String>[];
  var current = <String>[];
  void flushCurrent() {
    if (current.isNotEmpty) {
      parts.add(current.join('\n\n'));
      current = <String>[];
    }
  }

  for (final bucket in buckets) {
    if (_lines(bucket.join('\n\n')) > threshold) {
      // One family over the cap: flush, then chunk it into <= cap parts.
      flushCurrent();
      var chunk = <String>[];
      for (final slice in bucket) {
        if (chunk.isNotEmpty &&
            _lines([...chunk, slice].join('\n\n')) > threshold) {
          parts.add(chunk.join('\n\n'));
          chunk = <String>[slice];
        } else {
          chunk = [...chunk, slice];
        }
      }
      if (chunk.isNotEmpty) parts.add(chunk.join('\n\n'));
    } else {
      if (current.isNotEmpty &&
          _lines([...current, ...bucket].join('\n\n')) > threshold) {
        flushCurrent();
      }
      current.addAll(bucket);
    }
  }
  flushCurrent();

  return GroupedPartsPlan([
    for (var i = 0; i < parts.length; i++) GroupedPart(i + 1, parts[i]),
  ]);
}

/// The per-node helper name suffixes the emitter adds (`<Name>MockData`,
/// `<Name>Lenses`, `<Name>Patch`, `<Name>Descriptor`, `_<Name>Descriptor`),
/// aliased back to [cleanName] so a family's helpers travel with it.
List<String> _helperAliases(String cleanName) => [
  '${cleanName}MockData',
  '${cleanName}Lenses',
  '${cleanName}Patch',
  '_${cleanName}Descriptor',
  '${cleanName}Descriptor',
];

/// The top-level declaration name, or null when the declaration carries none
/// (rare at top level — such a declaration falls to the shared bucket, which is
/// still emitted, just not family-grouped). Analyzer 14 accessors:
/// `ClassDeclaration`/`EnumDeclaration` expose `namePart`, `TypeAlias` is the
/// typedef type, and extensions are optionally named.
String? _declarationName(
  CompilationUnitMember declaration,
) => switch (declaration) {
  ClassDeclaration classDeclaration =>
    classDeclaration.namePart.typeName.lexeme,
  EnumDeclaration enumDeclaration => enumDeclaration.namePart.typeName.lexeme,
  FunctionDeclaration functionDeclaration => functionDeclaration.name.lexeme,
  MixinDeclaration mixinDeclaration => mixinDeclaration.name.lexeme,
  TypeAlias typedefDeclaration => typedefDeclaration.name.lexeme,
  ExtensionDeclaration extensionDeclaration =>
    extensionDeclaration.name?.lexeme,
  _ => null,
};

int _lines(String source) => source.isEmpty ? 0 : source.split('\n').length;

/// The grouped-parts emission path (issue #1729) and its directive guard,
/// kept out of the core builder so `builder_core_build.dart` stays under the
/// #1581 450 LOC ceiling — the grouped orchestration belongs to the grouped
/// file, not the single-part core.
extension _ZorphyPartEmission on _ZorphySharedPartBuilder {
  /// Writes the grouped (or, when no family crosses the threshold, single)
  /// output for a library whose grouping is enabled. The plan slices the exact
  /// single output, so partitioning cannot change the emitted surface.
  Future<void> _emitGrouped(
    BuildStep buildStep, {
    required String singleSource,
    required PolymorphicIr resolvedIr,
    required Set<String> localNames,
    required CompilationUnit? compilationUnit,
    required Uri inputUri,
    required LanguageVersion? languageVersion,
    required TrailingCommas trailingCommas,
    required String libraryFileName,
  }) async {
    final outputId = buildStep.inputId.changeExtension('.zorphy.dart');
    final lastDot = inputUri.path.lastIndexOf('.');
    final expectedPartUri = lastDot < 0
        ? inputUri
        : inputUri.replace(
            path: '${inputUri.path.substring(0, lastDot)}.zorphy.dart',
          );
    final partOf = '// dart format width=80\npart of \'$libraryFileName\';\n\n';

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
}
