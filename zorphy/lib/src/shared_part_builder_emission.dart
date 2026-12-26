part of 'shared_part_builder.dart';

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

/// The language version to format generated parts at.
///
/// Format at the CONSUMER's language version: the repo gate writes the part
/// with `dart format`, which applies the file's language version, so the
/// emitted bytes must be canonical there. Flooring up to 3.13 (#1358) made
/// 3.11/3.12 consumers emit the 3.13 form, which joins long `expected:`
/// literals that their 3.11/3.12 gate splits — regeneration was dirty
/// (#1366). pub `dart_style 3.1.14` at the consumer langver matches the SDK
/// gate there (it splits those long literals), so no floor is needed; a
/// 3.13+ consumer is unchanged (the floor was a no-op for them).
@visibleForTesting
Version canonicalFormatVersion(LanguageVersion? languageVersion) {
  if (languageVersion == null) return DartFormatter.latestLanguageVersion;
  return Version.parse('${languageVersion.major}.${languageVersion.minor}.0');
}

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
/// package config); it is formatted at [canonicalFormatVersion] of it — the
/// consumer's own language version, which is what the repo gate formats at —
/// falling back to [DartFormatter.latestLanguageVersion] only when the lookup
/// fails, matching dart_style's CLI resolution so the consumer's own
/// `dart format` produces the same bytes (#585).
///
/// Both [FormatterException] (the source is not a parseable library — never
/// expected for a composed part) and [UnexpectedOutputException] (the
/// formatter's internal "only whitespace changed" sanity check failed) fall
/// back to the raw source rather than failing the build.
String _format(String source, {LanguageVersion? languageVersion}) {
  final version = canonicalFormatVersion(languageVersion);
  try {
    return DartFormatter(languageVersion: version).format(source);
  } on FormatterException {
    return source;
  } on UnexpectedOutputException {
    return source;
  }
}
