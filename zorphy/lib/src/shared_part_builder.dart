import 'dart:async';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart' hide UnexpectedOutputException;
import 'package:dart_style/dart_style.dart';
import 'package:meta/meta.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:source_gen/source_gen.dart';

import 'emission/archetype_composer.dart';
import 'parser/archetype_parser.dart';
import 'parser/hierarchy_resolver.dart';
import 'parser/polymorphic_ir.dart';

final class _CachedIr {
  const _CachedIr(this.ir, this.libraries);

  final PolymorphicIr ir;
  final List<LibraryElement> libraries;
}

/// A [Builder] that emits generated source into a single colocated part file
/// per library, rather than one output file per annotated class.
///
/// Existing libraries keep `<library>.zorphy.dart`; CLI/MCP v3 scaffolds that
/// declare `part '<library>.g.dart';` receive that extension. Both are plain
/// `build_to: source` outputs, and all classes in a library still share one
/// compilation unit.
///
/// This is deliberately NOT build_runner's `adds_to_library` /
/// [BuildStep.librarySourceSink] shared part: build_runner forces that output
/// under its reserved `_br_/` tree (`build_runner`'s `br_outputs.dart`)
/// regardless of the consumer's `part` directive, which is exactly the mirror
/// tree #309 retires. A plain output builder writing `<library>.zorphy.dart`
/// colocated with the source is the v2 shape, carrying the v3 content.
Builder zorphySharedPartBuilder(BuilderOptions options) {
  return _ZorphySharedPartBuilder();
}

class _ZorphySharedPartBuilder extends Builder {
  @override
  Map<String, List<String>> get buildExtensions => {
    '.dart': ['.zorphy.dart', '.g.dart'],
  };

  @override
  Future<void> build(BuildStep buildStep) async {
    final resolver = buildStep.resolver;
    if (!await resolver.isLibrary(buildStep.inputId)) return;

    final inputLibrary = await resolver.libraryFor(
      buildStep.inputId,
      allowSyntaxErrors: true,
    );
    // Resolve the same-package import closure so transitive bases are visible.
    final libraries = _samePackageClosure(inputLibrary);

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
    final output = const ArchetypeComposer().compose(
      localIr,
      onlyNodeQualNames: localNames,
    );
    if (output.isEmpty) return;

    // Emit one colocated part beside the input library. A source that declares
    // the CLI/MCP `.g.dart` part gets that name; every existing `.zorphy.dart`
    // library keeps its established output. This remains a plain
    // `build_to: source` output, never an `_br_/` mirror tree.
    //
    // Select the output from the PARSED part directives, not raw source text:
    // a regex over the source matches a commented-out directive and misses a
    // double-quoted one, either of which would pick the wrong extension. The
    // directive URI is compared against this library's own colocated basename,
    // so a mismatched part name never selects an extension the library did not
    // ask for.
    final libraryFileName = buildStep.inputId.pathSegments.last;
    final baseName = libraryFileName.endsWith('.dart')
        ? libraryFileName.substring(0, libraryFileName.length - '.dart'.length)
        : libraryFileName;
    var hasGPart = false;
    var hasZorphyPart = false;
    for (final fragment in inputLibrary.fragments) {
      for (final part in fragment.partIncludes) {
        final uri = part.uri;
        if (uri is! DirectiveUriWithRelativeUriString) continue;
        final name = uri.relativeUriString;
        if (name == '$baseName.g.dart') hasGPart = true;
        if (name == '$baseName.zorphy.dart') hasZorphyPart = true;
      }
    }
    final extension = hasGPart && !hasZorphyPart ? '.g.dart' : '.zorphy.dart';
    final outputId = buildStep.inputId.changeExtension(extension);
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
    final packageConfig = await buildStep.packageConfig;
    final languageVersion = packageConfig
        .packageOf(buildStep.inputId.uri)
        ?.languageVersion;
    final source = _format(
      '$partOf${_withLintHeader(output)}',
      languageVersion: languageVersion,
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
        for (final imported in fragment.libraryImports) {
          final importedLibrary = imported.importedLibrary;
          if (importedLibrary == null) continue;
          if (importedLibrary.uri.pathSegments.first != rootPackage) continue;
          if (seen.add(importedLibrary)) pending.add(importedLibrary);
        }
      }
    }
    return result;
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
  static Object? _irCacheSession;
  static LibraryElement? _irCacheRoot;

  /// Bound retained graphs; clearing only sacrifices a cache hit.
  static const int _irCacheLimit = 128;
  static const int _libraryIrCacheLimit = 512;

  @visibleForTesting
  Future<PolymorphicIr> resolveWithCache(
    BuildStep buildStep,
    List<LibraryElement> libraries,
    LibraryElement root,
  ) async {
    final Object? session = root.session;
    if (session == null) {
      if (!identical(root, _irCacheRoot)) {
        _irCacheRoot = root;
        _irCache.clear();
        _libraryIrCache.clear();
      }
    } else if (!identical(session, _irCacheSession)) {
      _irCacheSession = session;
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
      if (_irCache.length >= _irCacheLimit) _irCache.clear();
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
      if (_libraryIrCache.length >= _libraryIrCacheLimit) {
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

/// The `// ignore_for_file` header `PartBuilder` used to prepend.
///
/// Without this every consumer would lint generated code it cannot edit, under
/// its own `analysis_options.yaml`. A comment is not a directive, so it does
/// not disturb the `part of` header the file carries.
String _withLintHeader(String output) =>
    '// ignore_for_file: UNNECESSARY_CAST\n'
    '// ignore_for_file: type=lint\n'
    '$output';

/// Formats assembled generated source so the written part is a fixed point of
/// [DartFormatter] (issue #584).
///
/// The composer emits each fragment already formatted, but joins them with a
/// blank line and the `part of` header adds another, leaving two blank lines
/// between top-level declarations. Formatting the whole library once at the
/// write boundary collapses that to the canonical layout, so a regeneration is
/// a byte-clean no-op against the committed part.
///
/// [languageVersion] is the consumer's resolved language version (from its
/// package config); it falls back to [DartFormatter.latestLanguageVersion] only
/// when the lookup fails, matching dart_style's CLI resolution so the
/// consumer's own `dart format` produces the same bytes (#585).
///
/// Both [FormatterException] (the source is not a parseable library — never
/// expected for a composed part) and [UnexpectedOutputException] (the
/// formatter's internal "only whitespace changed" sanity check failed) fall
/// back to the raw source rather than failing the build.
String _format(String source, {LanguageVersion? languageVersion}) {
  final version = languageVersion == null
      ? DartFormatter.latestLanguageVersion
      : Version(languageVersion.major, languageVersion.minor, 0);
  try {
    return DartFormatter(languageVersion: version).format(source);
  } on FormatterException {
    return source;
  } on UnexpectedOutputException {
    return source;
  }
}

@visibleForTesting
Future<PolymorphicIr> resolveSharedPartIrWithCacheForTest(
  BuildStep buildStep,
  List<LibraryElement> libraries,
  LibraryElement root,
) => _ZorphySharedPartBuilder().resolveWithCache(buildStep, libraries, root);
