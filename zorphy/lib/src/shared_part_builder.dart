import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart' hide UnexpectedOutputException;
import 'package:dart_style/dart_style.dart';
import 'package:logging/logging.dart';
import 'package:meta/meta.dart';
import 'package:path/path.dart' as p;
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:source_gen/source_gen.dart';
import 'package:yaml/yaml.dart';

import 'emission/archetype_composer.dart';
import 'emission/mock_fixture_emitter.dart';
import 'parser/archetype_parser.dart';
import 'parser/hierarchy_resolver.dart';
import 'parser/polymorphic_ir.dart';
import 'plugin/zorphy_plugin.dart';

part 'shared_part_builder/builder_core_graph.dart';
part 'shared_part_builder/builder_core_build.dart';
part 'shared_part_builder/builder_core_support.dart';
part 'shared_part_builder/contract_visibility.dart';
part 'shared_part_builder/grouped_parts.dart';
part 'shared_part_builder_emission.dart';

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
Builder zorphySharedPartBuilder(
  BuilderOptions options, {
  PluginRegistry? registry,
}) {
  return _ZorphySharedPartBuilder(
    registry: registry,
    groupedPartThreshold: groupedPartThresholdFromOptions(options),
  );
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
  ) => _BuilderCoreSupport._cacheValidFor(session, root, previous);

  static int get irLimit => _ZorphySharedPartBuilder.irCacheLimit;

  static set irLimit(int value) =>
      _ZorphySharedPartBuilder.irCacheLimit = value;

  static int get libraryIrLimit => _ZorphySharedPartBuilder.libraryIrCacheLimit;

  static set libraryIrLimit(int value) =>
      _ZorphySharedPartBuilder.libraryIrCacheLimit = value;

  /// Test-visible (#1438): the package-graph cache is keyed per analysis
  /// session (an `Expando` on the session, then per package root). Returns
  /// the URIs of the libraries in the graph cached for [rootPath] under
  /// [session], or empty when that session/root pair has no cached graph.
  /// A new session must not observe a graph built under a previous session,
  /// so a test builds in one session, adds a library, builds in a NEW session,
  /// and asserts the new session's graph contains the library while the old
  /// session's does not.
  static List<String> packageGraphLibrariesFor(
    Object session,
    String rootPath,
  ) {
    final graph =
        _ZorphySharedPartBuilder._packageGraphCache[session]?[rootPath];
    return graph?.libraries.map((l) => l.uri.toString()).toList() ??
        const <String>[];
  }

  /// Test-visible (#1567): the POSIX relative-path conversion, so the
  /// Windows-separator branch can be exercised with Windows-style paths on any
  /// host (a POSIX filesystem never yields a `\` separator via the real API).
  static String posixRelative(String entityPath, String libDirPath) =>
      _BuilderCoreSupport._posixRelative(entityPath, libDirPath);

  static void reset() {
    _ZorphySharedPartBuilder._irCache.clear();
    _ZorphySharedPartBuilder._libraryIrCache.clear();
    _ZorphySharedPartBuilder._irCacheKey = null;
    // #1438: the per-session _PkgGraph Expando has no in-place clear, so
    // replace it — drops every session's retained graphs.
    _ZorphySharedPartBuilder._packageGraphCache = Expando();
  }
}
