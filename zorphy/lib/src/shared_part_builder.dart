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

part 'shared_part_builder/builder_core.dart';
part 'shared_part_builder/contract_visibility.dart';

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
