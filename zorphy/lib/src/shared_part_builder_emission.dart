part of 'shared_part_builder.dart';

typedef _FormatterKey = (Version, TrailingCommas);

/// Memoized [DartFormatter]s keyed by the exact pair the formatter is built
/// from, so repeated builds with the same consumer language version and
/// trailing-commas policy reuse one formatter instead of allocating a new one
/// per build step (#1592). Bounded by the distinct configs consumers can
/// request (a few language versions x two policies).
final Map<_FormatterKey, DartFormatter> _formatterCache = {};

/// Number of [DartFormatter] constructions, observed by the memoization
/// regression test (#1592): it must stay flat across repeated identical keys
/// once memoized.
int _formatterConstructions = 0;

DartFormatter _formatterFor(Version version, TrailingCommas trailingCommas) {
  final key = (version, trailingCommas);
  final cached = _formatterCache[key];
  if (cached != null) return cached;
  final created = DartFormatter(
    languageVersion: version,
    trailingCommas: trailingCommas,
  );
  _formatterConstructions++;
  _formatterCache[key] = created;
  return created;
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
/// [trailingCommas] is the consumer's formatter policy, read from its
/// `analysis_options.yaml` `formatter.trailing_commas` (default
/// [TrailingCommas.automate]); the formatter is built with it so the emitted
/// bytes are a fixed point of the consumer's own `dart format`. A
/// `trailing_commas: preserve` consumer must not receive the automated
/// `List.unmodifiable([…])` form its gate rewrites to the expanded form
/// (arrrrny/zorphy#1372).
///
/// Both [FormatterException] (the source is not a parseable library — never
/// expected for a composed part) and [UnexpectedOutputException] (the
/// formatter's internal "only whitespace changed" sanity check failed) fall
/// back to the raw source rather than failing the build.
String _format(
  String source, {
  LanguageVersion? languageVersion,
  TrailingCommas trailingCommas = TrailingCommas.automate,
  String? sourcePath,
}) {
  final version = canonicalFormatVersion(languageVersion);
  try {
    final formatter = _formatterFor(version, trailingCommas);
    return formatter.format(source, uri: sourcePath);
  } on FormatterException catch (error) {
    throw InvalidGenerationSourceError(
      'zorphy emitted Dart that dart_style cannot parse: ${error.message}'
      '${sourcePath == null ? '' : ' ($sourcePath)'}',
    );
  } on UnexpectedOutputException catch (error) {
    throw InvalidGenerationSourceError(
      'zorphy emitted Dart that dart_style rejected: $error'
      '${sourcePath == null ? '' : ' ($sourcePath)'}',
    );
  }
}

/// Test seam exposing [_format] so its formatter-failure path can be driven
/// directly ([_format] is private; the repo's other emission seams —
/// [languageVersionOf], [canonicalFormatVersion] — follow this
/// @visibleForTesting pattern). Added for issue #1490's regression test; the
/// rethrow itself lives in [_format].
@visibleForTesting
String formatSourceForTest(
  String source, {
  LanguageVersion? languageVersion,
  TrailingCommas trailingCommas = TrailingCommas.automate,
  String? sourcePath,
}) => _format(
  source,
  languageVersion: languageVersion,
  trailingCommas: trailingCommas,
  sourcePath: sourcePath,
);

@visibleForTesting
int get formatterConstructionsForTest => _formatterConstructions;

@visibleForTesting
void resetFormatterCachesForTest() {
  _formatterCache.clear();
  _formatterConstructions = 0;
}

/// The trailing-commas policy the consumer's formatter config asks for.
///
/// Reads the effective `analysis_options.yaml` nearest the consumer library
/// and returns its `formatter.trailing_commas` (`preserve` or `automate`),
/// defaulting to [TrailingCommas.automate] when the file is absent, does not
/// set it, or cannot be parsed — so a consumer that never configured it keeps
/// the historical behavior and the fix does not force a policy on it. The
/// generated part sits beside the input library, so the analysis options that
/// govern it are the ones nearest the input file; the input library's URI is
/// used (not the package-config root) because some build contexts hand asset:
/// roots rather than `file:` ones. As with the analyzer, this reads the
/// nearest `analysis_options.yaml` and does not chase `include:` directives; a
/// consumer setting the policy only through an included file is out of scope
/// (not the shape of the consumers this serves).
TrailingCommas consumerTrailingCommas(
  PackageConfig packageConfig,
  AssetId inputId,
  Uri inputLibraryUri,
) {
  // Resolve the input library's filesystem path (its own URI when it is a
  // real source file; otherwise via the package config — build runners hand
  // `package:` URIs, which are lib-relative). See
  // _resolveConsumerLibraryPath (#1372: the asset-id path silently missed the
  // consumer's analysis_options.yaml and defaulted to automate).
  final String? inputFilePath = _resolveConsumerLibraryPath(
    packageConfig,
    inputId,
    inputLibraryUri,
  );
  if (inputFilePath == null) return TrailingCommas.automate;
  var dir = File(inputFilePath).parent;
  while (true) {
    final options = File('${dir.path}/analysis_options.yaml');
    if (options.existsSync()) {
      return _parseTrailingCommas(options) ?? TrailingCommas.automate;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break; // filesystem root
    dir = parent;
  }
  return TrailingCommas.automate;
}

/// Resolves the consumer library's filesystem path so its
/// `analysis_options.yaml` can be found by walking upward.
///
/// Prefers [inputLibraryUri]: build runners hand `package:` URIs for library
/// inputs rather than `file:` ones. A `package:` URI is either lib-relative
/// (`package:pkg/x.dart`) or absolute to the package root
/// (`package:pkg/lib/x.dart`, build_runner's AssetId path includes `lib/`); both
/// map to `<root>/lib/<path>` without doubling `lib/`.
///
/// When the input library is handed as an `asset:` URI with no filesystem path
/// — the build-context shape (arrrrny/zorphy#1379) — the consumer root is still
/// resolvable from the [packageConfig] by the package name, which is taken from
/// [inputId] when it carries one and otherwise derived from the
/// `asset:packages/<pkg>/...` segment of the asset path. The AssetId's own URI
/// is a fallback when the library URI is asset:. Returns the first candidate
/// that exists on disk, and null when none resolves so the caller defaults to
/// automate (arrrrny/zorphy#1372/#1379).
String? _resolveConsumerLibraryPath(
  PackageConfig packageConfig,
  AssetId inputId,
  Uri inputLibraryUri,
) {
  final candidates = <String>[];
  void addCandidate(Uri uri) {
    if (uri.scheme == 'file') {
      candidates.add(uri.toFilePath());
      return;
    }
    if (uri.scheme == 'package') {
      final segments = uri.pathSegments;
      if (segments.length < 2) return;
      final package = packageConfig[segments.first];
      if (package == null || package.root.scheme != 'file') return;
      final rootPath = package.root.toFilePath();
      final tail = segments.skip(1).join('/');
      // The standard form (`package:pkg/lib/x.dart`) already carries `lib/`; the
      // lib-relative form (`package:pkg/x.dart`) does not. Prefer the standard
      // form when the tail starts with `lib/` so the constructed path never
      // doubles it (review of #1376).
      candidates.add(
        tail.startsWith('lib/') ? '$rootPath/$tail' : '$rootPath/lib/$tail',
      );
      return;
    }
    // asset:/other — resolve through a package root by package name: the
    // AssetId's package when it has one, else the package encoded in the
    // asset path's `packages/<pkg>/` segment.
    final packageName = _packageNameFor(packageConfig, inputId, uri);
    if (packageName == null) return;
    final root = packageConfig[packageName]?.root;
    if (root == null || root.scheme != 'file') return;
    final relative = _pathUnderPackage(inputId, uri, packageName);
    if (relative == null) return;
    candidates.add('${root.toFilePath()}/$relative');
  }

  addCandidate(inputLibraryUri);
  // The AssetId's own URI is a second route: a build may hand an asset:
  // library URI alongside a package:/file: AssetId (or vice versa).
  addCandidate(inputId.uri);
  if (inputId.package.isNotEmpty) {
    final root = packageConfig[inputId.package]?.root;
    if (root != null && root.scheme == 'file') {
      candidates.add('${root.toFilePath()}/${inputId.pathSegments.join('/')}');
    }
  }
  // build_runner's builder packageConfig maps EVERY root to an `asset:` URI
  // (build_step_impl `_transformToAssetUris`), so the on-disk-config file root
  // above is absent in a real build. Recover it by walking up from the build
  // working directory to the nearest `.dart_tool/package_config.json` (which
  // carries the FILE roots) and resolving the consumer library through that
  // root — so the consumer's analysis_options.yaml is still found and its
  // trailing_commas honored in the build context (arrrrny/zorphy#1372
  // build-context gap; the cwd walk-up also backs #1383's helper).
  final fsRoot = _filesystemRootFromCwd(inputId.package);
  if (fsRoot != null) {
    final segments = inputLibraryUri.pathSegments;
    if (segments.isNotEmpty && segments.first == inputId.package) {
      final rest = segments.skip(1).join('/');
      if (rest.startsWith('lib/')) {
        // A path that already starts with lib/ keeps the single
        // lib-relative candidate.
        candidates.add('${fsRoot.toFilePath()}/$rest');
      } else {
        // Prefer the lib-relative form: when both <root>/<rest> and
        // <root>/lib/<rest> exist the resolver must pick the package's
        // lib/ file (review of #1424). The root-level candidate is kept
        // second so the fallback still resolves when only it exists.
        candidates.add('${fsRoot.toFilePath()}/lib/$rest');
        candidates.add('${fsRoot.toFilePath()}/$rest');
      }
    } else if (inputId.package.isNotEmpty) {
      candidates.add(
        '${fsRoot.toFilePath()}/${inputId.pathSegments.join('/')}',
      );
    }
  }
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// The filesystem root of [packageName] read from the nearest
/// `.dart_tool/package_config.json` walking up from the build working
/// directory. Returns null when no config lists the package with a file root.
Uri? _filesystemRootFromCwd(String packageName) {
  final Directory start;
  try {
    start = Directory.current;
  } on FileSystemException {
    // The build working directory was removed mid-build: there is no cwd to
    // walk up from, so there is no on-disk root to recover (review of #1424).
    return null;
  }
  var dir = start;
  for (var i = 0; i < 32; i++) {
    final configFile = File('${dir.path}/.dart_tool/package_config.json');
    if (configFile.existsSync()) {
      try {
        final config =
            jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
        for (final raw in (config['packages'] as List<dynamic>? ?? const [])) {
          final entry = raw as Map<String, dynamic>;
          if (entry['name'] != packageName) continue;
          final rootUri = Uri.parse(entry['rootUri'] as String);
          // rootUri is relative to the directory holding package_config.json
          // (i.e. <dir>/.dart_tool/); resolve it there, verifying lib/ exists.
          final base = Uri.file('${dir.path}/.dart_tool/');
          final root = rootUri.isAbsolute ? rootUri : base.resolveUri(rootUri);
          if (root.scheme == 'file' &&
              Directory('${root.toFilePath()}/lib').existsSync()) {
            return root;
          }
          final alt = Uri.file(dir.path).resolveUri(rootUri);
          if (alt.scheme == 'file' &&
              Directory('${alt.toFilePath()}/lib').existsSync()) {
            return alt;
          }
        }
      } on Object catch (_) {
        // malformed/unreadable config: keep walking up
      }
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break; // reached the filesystem root
    dir = parent;
  }
  return null;
}

/// The package name for an `asset:`/non-file URI: the AssetId's package when
/// it has one, else the package in the asset path's `packages/<pkg>/`
/// segment, else null when neither yields a package.
String? _packageNameFor(PackageConfig packageConfig, AssetId inputId, Uri uri) {
  if (inputId.package.isNotEmpty) return inputId.package;
  final segments = uri.pathSegments;
  final packagesIndex = segments.indexOf('packages');
  if (packagesIndex >= 0 && packagesIndex + 1 < segments.length) {
    return segments[packagesIndex + 1];
  }
  return null;
}

/// The input library's path relative to its package root (`lib/x.dart`), or
/// null when it cannot be determined for [packageName].
String? _pathUnderPackage(
  AssetId inputId,
  Uri inputLibraryUri,
  String packageName,
) {
  if (inputId.package == packageName) {
    return inputId.pathSegments.join('/');
  }
  final segments = inputLibraryUri.pathSegments;
  final packagesIndex = segments.indexOf('packages');
  final start = packagesIndex >= 0 && segments[packagesIndex + 1] == packageName
      ? packagesIndex + 2
      : 0;
  if (start >= segments.length) return null;
  return segments.skip(start).join('/');
}

/// Reads `formatter.trailing_commas` from [options]; null when the file does
/// not set it (the effective policy then defaults to automate, matching the
/// consumer's own `dart format`).
TrailingCommas? _parseTrailingCommas(File options) {
  try {
    final doc = loadYaml(options.readAsStringSync());
    if (doc is! YamlMap) return null;
    final formatter = doc['formatter'];
    if (formatter is! YamlMap) return null;
    return switch (formatter['trailing_commas']) {
      'preserve' => TrailingCommas.preserve,
      'automate' => TrailingCommas.automate,
      _ => null,
    };
  } on Object catch (_) {
    // Genuine boundary: the options file is optional and best-effort — a
    // missing, unreadable or malformed file means "not set", not a build
    // error. Naming `Object` keeps the catch explicit at this boundary.
    return null;
  }
}
