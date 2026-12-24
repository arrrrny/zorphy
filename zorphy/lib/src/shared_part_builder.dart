import 'dart:async';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart' hide UnexpectedOutputException;
import 'package:dart_style/dart_style.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:source_gen/source_gen.dart';

import 'emission/archetype_composer.dart';
import 'emission/mock_fixture_emitter.dart';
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
/// The output is always `<library>.zorphy.dart` (arrrrny/zorphy#1019): Zorphy
/// never claims `.g.dart`, so `source_gen`'s combining builder and the part
/// generators behind it (json_serializable, riverpod, freezed, …) can own that
/// extension in the same library without conflicting outputs. It is a plain
/// `build_to: source` output, and all classes in a library still share one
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

  Future<void> _build(BuildStep buildStep) async {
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
      visibleMockContracts: visibleMockContracts(inputLibrary, ir),
      visibleNodeNames: visibleNodeNames(inputLibrary, ir),
      foreignMockContracts: foreignMockContracts(inputLibrary, localIr),
    );
    if (output.isEmpty) return;

    // Emit one colocated part beside the input library, always named
    // `<library>.zorphy.dart` (arrrrny/zorphy#1019): Zorphy claims that
    // extension exclusively and leaves `.g.dart` to source_gen's combining
    // builder. This remains a plain `build_to: source` output, never an
    // `_br_/` mirror tree.
    final libraryFileName = buildStep.inputId.pathSegments.last;
    final outputId = buildStep.inputId.changeExtension('.zorphy.dart');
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
    final languageVersion = languageVersionOf(packageConfig, buildStep.inputId);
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

/// The `// ignore_for_file` header `PartBuilder` used to prepend.
///
/// Without this every consumer would lint generated code it cannot edit, under
/// its own `analysis_options.yaml`. A comment is not a directive, so it does
/// not disturb the `part of` header the file carries.
///
/// `UNNECESSARY_CAST` is deliberately NOT suppressed (issue #1113): a cast the
/// analyzer can prove redundant is an emitter defect, and AGENTS.md §3.2
/// requires the emitted code to be clean of it without a blanket ignore.
String _withLintHeader(String output) =>
    '// ignore_for_file: type=lint\n'
    '$output';

/// The language version of the package that owns [inputId], or null when the
/// package config does not list it.
///
/// [PackageConfig.packageOf] resolves FILESYSTEM uris against each package's
/// root directory, but a build asset's [AssetId.uri] is a `package:` uri (or
/// `asset:` outside `lib/`), which it always answers null for. The null then
/// silently fell back to [DartFormatter.latestLanguageVersion], so the part was
/// written in the latest style while a consumer on an older language version
/// re-formatted it (issue #1232). The asset already carries its package name,
/// so look that up directly.
@visibleForTesting
LanguageVersion? languageVersionOf(
  PackageConfig packageConfig,
  AssetId inputId,
) => packageConfig[inputId.package]?.languageVersion;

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
      : Version.parse('${languageVersion.major}.${languageVersion.minor}.0');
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

/// Test-visible view of the shared-part IR caches.
///
/// The eviction branches are bounded by constants no unit test can reach with
/// real resolutions, so the bounds are writable here and the retained entry
/// counts readable: a test lowers a bound, drives N resolutions with distinct
/// digests, and asserts the cache cleared.
@visibleForTesting
class SharedPartCacheDebug {
  SharedPartCacheDebug._();

  static int get irLength => _ZorphySharedPartBuilder._irCache.length;

  static int get libraryIrLength =>
      _ZorphySharedPartBuilder._libraryIrCache.length;

  static Object? get key => _ZorphySharedPartBuilder._irCacheKey;

  static bool validFor(
    Object? session,
    LibraryElement root,
    Object? previous,
  ) => _ZorphySharedPartBuilder._cacheValidFor(session, root, previous);

  static int get irLimit => _ZorphySharedPartBuilder.irCacheLimit;

  static set irLimit(int value) =>
      _ZorphySharedPartBuilder.irCacheLimit = value;

  static int get libraryIrLimit => _ZorphySharedPartBuilder.libraryIrCacheLimit;

  static set libraryIrLimit(int value) =>
      _ZorphySharedPartBuilder.libraryIrCacheLimit = value;

  static void reset() {
    _ZorphySharedPartBuilder._irCache.clear();
    _ZorphySharedPartBuilder._libraryIrCache.clear();
    _ZorphySharedPartBuilder._irCacheKey = null;
  }
}

/// The CONCRETE node names whose `<Name>MockData` [library] can actually
/// NAME through its imports.
///
/// The mock seeder calls the factory by its unqualified top-level name, so a
/// contract is only seedable when that name is in scope. An import
/// combinator can bring the node's class in while hiding its MockData
/// (`import 'load_phase.dart' show LoadPhase`), and the generated part would
/// then reference a class the library cannot see. A node declared by
/// [library] itself is always visible; an imported node must be reachable
/// through an import directive (and its export chain) whose combinators leave
/// `<Name>MockData` visible.
@visibleForTesting
Set<String> visibleMockContracts(LibraryElement library, PolymorphicIr ir) => {
  for (final node in ir.nodes.values)
    if (_mockFactoryVisible(library, node)) node.cleanName,
};

bool _mockFactoryVisible(LibraryElement library, ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  // A hand-built IR carries no library identity: nothing is known to be
  // hidden, so the node stays a contract.
  if (separator < 0) return true;
  final declaringUri = node.qualifiedName.substring(0, separator);
  if (declaringUri == library.uri.toString()) return true;
  return _importableFrom(library, declaringUri, '${node.cleanName}MockData');
}

/// The archetype types declared OUTSIDE the resolved graph whose
/// `<Name>MockData` [library] can name (arrrrny/zorphy#1262).
///
/// The mock seeder seeds a field by recursion when its type is a bare `$`
/// contract, a contract of this run, or a registered interface. A field typed
/// with the CONCRETE class of an archetype generated in another package
/// (`ZfaMoney` from `zuraffa_core`) is none of those, so `MockData.single()`
/// refused it even though that package ships `ZfaMoneyMockData`.
///
/// The `$<Name>` contract is the archetype proof: the annotation lives on it,
/// never on the generated class. Both it and `<Name>MockData` are resolved in
/// [library]'s scope, so an import combinator hiding either name keeps the
/// type out of the set instead of emitting a reference that cannot compile.
@visibleForTesting
Set<String> foreignMockContracts(LibraryElement library, PolymorphicIr ir) {
  final prefix = '${library.uri}#';
  final known = {for (final node in ir.nodes.values) node.cleanName};
  final names = <String>{};
  for (final node in ir.nodes.values) {
    if (!node.qualifiedName.startsWith(prefix)) continue;
    for (final field in MockFixtureEmitter.payloadFields(node)) {
      for (final match in _typeIdentifiers.allMatches(field.type)) {
        final name = match.group(0)!;
        if (known.contains(name)) continue;
        if (_foreignMockSeeds(library, name)) names.add(name);
      }
    }
  }
  return Set.unmodifiable(names);
}

/// Every identifier in a type spelling (`List<ZfaMoney?>` → `List`, `ZfaMoney`).
final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');

/// The zorphy archetype base interfaces every generated concrete carries:
/// a value, an entity or a union root implements exactly one of them instead
/// of its `$` contract (arrrrny/zorphy#1301).
const Set<String> _archetypeBaseNames = {
  'ZorphyValueBase',
  'ZorphyEntityBase',
  'ZorphyUnionBase',
};

/// Whether [library] is the `zorphy_annotation` library that declares the
/// canonical archetype bases — the identity a generated concrete must
/// implement, not a foreign look-alike that merely shares the name.
bool _isCanonicalArchetypeBaseLibrary(LibraryElement library) =>
    library.uri.toString().startsWith('package:zorphy_annotation/');

/// Whether [concrete] is a zorphy-generated archetype: one of its supertypes
/// is a canonical zorphy base interface.
///
/// The bases are resolved from [concrete]'s own library scope, but a base
/// only counts when it is the canonical one declared by `zorphy_annotation`.
/// A foreign library can declare its own `ZorphyValueBase` and implement it
/// with a non-archetype class, which a name-only lookup would accept and
/// wrongly register (arrrrny/zorphy#1301 hardening) — so the declaring
/// library, not the resolved name, is the identity.
bool _isZorphyGeneratedArchetype(ClassElement concrete) {
  final scope = concrete.library.firstFragment.scope;
  final bases = <ClassElement>{};
  for (final name in _archetypeBaseNames) {
    final base = scope.lookup(name).getter;
    if (base is! ClassElement) continue;
    // Match the canonical base by declaring-library identity: a local
    // look-alike that shadows the real base in this scope is not one.
    if (!_isCanonicalArchetypeBaseLibrary(base.library)) continue;
    bases.add(base);
  }
  if (bases.isEmpty) return false;
  return concrete.allSupertypes.any((type) => bases.contains(type.element));
}

/// Whether [name], resolved in [library], is an archetype the foreign
/// `<Name>MockData` can honestly seed.
///
/// Three things must all hold, or registering the name emits a call that does
/// not compile:
///
/// - the field's CONCRETE class belongs to the `$<Name>` contract: a local
///   `class ZfaMoney {}` that shadows the imported archetype is a different
///   type, and the foreign MockData's value is not assignable to it;
/// - the MockData is the ARCHETYPE's own (declared beside the contract): a
///   consumer's same-named `class ZfaMoneyMockData {}` shadows the imported
///   one and carries none of the static seed builders;
/// - the MockData's seed builders return values ASSIGNABLE to the field's
///   resolved type: a consumer `class ZfaMoney implements $ZfaMoney` passes
///   the contract test, yet the imported `ZfaMoneyMockData.single()` returns
///   the foreign concrete class, which does not compile at that field;
/// - the MockData exposes the seed builders the mock seeder calls (`single`
///   for a required field, `maybeSingle` for a nullable one or a collection
///   element).
bool _foreignMockSeeds(LibraryElement library, String name) {
  final scope = library.firstFragment.scope;
  final fieldType = scope.lookup(name).getter;
  if (fieldType is! ClassElement) return false;
  final mock = scope.lookup('${name}MockData').getter;
  if (mock is! ClassElement) return false;
  // The contract may be hidden by a combinator that still exposes the
  // MockData, so fall back to the MockData's own library scope.
  final contract =
      scope.lookup('\$$name').getter ??
      mock.library.firstFragment.scope.lookup('\$$name').getter;
  if (contract is! ClassElement) return false;
  if (ArchetypeParser.parse(contract) == null) return false;
  if (mock.library != contract.library) return false;
  // A zorphy-generated concrete archetype does not implement its `$`
  // contract: the emitted class carries `ZorphyValueBase` /
  // `ZorphyEntityBase` / `ZorphyUnionBase` instead
  // (`final class ZfaMoney implements ZorphyValueBase, ...`), so the contract
  // check alone would reject a real generated foreign archetype
  // (arrrrny/zorphy#1301). Accept the concrete when it is the contract, a
  // subtype of it, or a zorphy-generated archetype; the assignability check
  // below still proves the seed fits the field.
  final implementsContract =
      fieldType == contract ||
      fieldType.allSupertypes.any((type) => type.element == contract);
  if (!implementsContract && !_isZorphyGeneratedArchetype(fieldType)) {
    return false;
  }
  final single = mock.getMethod('single');
  final maybeSingle = mock.getMethod('maybeSingle');
  if (single == null || !single.isStatic) return false;
  if (maybeSingle == null || !maybeSingle.isStatic) return false;
  // Sharing the contract is not enough: the seed's static type must reach
  // the field's type. `maybeSingle` may answer `null` (the seeder only uses
  // it where a `null` can be carried), so its non-null payload is judged.
  final typeSystem = library.typeSystem;
  final resolved = fieldType.thisType;
  if (!typeSystem.isSubtypeOf(single.returnType, resolved)) return false;
  return typeSystem.isSubtypeOf(
    typeSystem.promoteToNonNull(maybeSingle.returnType),
    resolved,
  );
}

/// The node names [library] can actually ADDRESS in its own source.
///
/// [ArchetypeComposer] treats a field whose type name is in this set as a
/// nested node, so the set must only contain names that really denote the
/// archetype from [library]. Two things can break that, and both are filtered
/// here:
///
/// - an import or export combinator (`hide Sibling`, `show Other`) can keep
///   the declaring library in the resolved closure while hiding the name;
/// - a same-named declaration can SHADOW the archetype, so the name resolves
///   to a class with no codec at all and the generated part would call
///   `toWire`/`fromWire` on it.
///
/// A node declared by [library] itself is always addressable. An imported
/// node must be reachable through an import directive (and its export chain)
/// whose combinators leave the name visible, and the library's scope must not
/// resolve that name to a different declaration. A name that resolves to
/// NOTHING is kept: in a real build a sibling's generated part is an output of
/// the same phase and unreadable, so the clean class a field names does not
/// resolve even though the archetype is exactly what the field means.
@visibleForTesting
Set<String> visibleNodeNames(LibraryElement library, PolymorphicIr ir) => {
  for (final node in ir.nodes.values)
    if (_nodeNameVisible(library, node)) node.cleanName,
};

bool _nodeNameVisible(LibraryElement library, ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  if (separator < 0) return true;
  final declaringUri = node.qualifiedName.substring(0, separator);
  if (declaringUri == library.uri.toString()) return true;
  final name = node.cleanName;
  if (!_importableFrom(library, declaringUri, name)) return false;
  final resolved = library.firstFragment.scope.lookup(name).getter;
  if (resolved == null) return true;
  return resolved.library?.uri.toString() == declaringUri;
}

/// Whether [name], declared by the library at [declaringUri], reaches
/// [library] through one of its imports: the import's own combinators must
/// leave it visible, and the imported library's export chain must carry it
/// to the declaring library (honoring every export's combinators).
bool _importableFrom(LibraryElement library, String declaringUri, String name) {
  for (final fragment in library.fragments) {
    for (final import in fragment.libraryImports) {
      final imported = import.importedLibrary;
      if (imported == null) continue;
      if (!_combinatorsExpose(import.combinators, name)) continue;
      if (_exportsName(imported, declaringUri, name)) return true;
    }
  }
  return false;
}

/// Whether [combinators] leave the top-level [name] visible: a `hide` of it
/// wins, and a `show` (when present) has to list it.
bool _combinatorsExpose(List<NamespaceCombinator> combinators, String name) {
  var hasShow = false;
  var shown = false;
  for (final combinator in combinators) {
    if (combinator is ShowElementCombinator) {
      hasShow = true;
      shown = shown || combinator.shownNames.contains(name);
    } else if (combinator is HideElementCombinator &&
        combinator.hiddenNames.contains(name)) {
      return false;
    }
  }
  return !hasShow || shown;
}

/// Whether [library]'s exported namespace can carry [name] from
/// [declaringUri], following export directives (and their combinators).
bool _exportsName(
  LibraryElement library,
  String declaringUri,
  String name, [
  Set<String>? seen,
]) {
  if (library.uri.toString() == declaringUri) return true;
  seen ??= <String>{};
  if (!seen.add(library.uri.toString())) return false;
  for (final fragment in library.fragments) {
    for (final export in fragment.libraryExports) {
      final exported = export.exportedLibrary;
      if (exported == null) continue;
      if (!_combinatorsExpose(export.combinators, name)) continue;
      if (_exportsName(exported, declaringUri, name, seen)) return true;
    }
  }
  return false;
}
