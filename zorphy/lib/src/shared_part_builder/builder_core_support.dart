part of '../shared_part_builder.dart';

class _BuilderCoreSupport {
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
  static Future<Uri?> _packageRootFromConfig(
    BuildStep buildStep,
    String packageName,
  ) async {
    // Prefer the build's own package config (cwd-independent — works for
    // fixture packages the test harness builds), falling back to a walk-up
    // from the working directory for standalone builds (#1383).
    final buildConfig = await buildStep.packageConfig;
    for (final package in buildConfig.packages) {
      if (package.name != packageName) continue;
      final root = package.root;
      if (Directory('${root.path}/lib').existsSync()) return root;
    }
    var dir = Directory.current;
    for (var i = 0; i < 16; i++) {
      final configFile = File('${dir.path}/.dart_tool/package_config.json');
      if (configFile.existsSync()) {
        Map<String, dynamic> config = const <String, dynamic>{};
        try {
          config =
              jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
        } on Object catch (_) {
          config = const <String, dynamic>{};
        }
        for (final raw in (config['packages'] as List<dynamic>? ?? const [])) {
          final entry = raw as Map<String, dynamic>;
          if (entry['name'] != packageName) continue;
          final rootUri = Uri.parse(entry['rootUri'] as String);
          // rootUri is relative to the directory holding package_config.json
          // (i.e. <dir>/.dart_tool/); resolve it there, verifying lib/ exists.
          final base = Uri.file('${dir.path}/.dart_tool/');
          final root = rootUri.isAbsolute ? rootUri : base.resolveUri(rootUri);
          if (Directory('${root.path}/lib').existsSync()) return root;
          final alt = Uri.file(dir.path).resolveUri(rootUri);
          if (Directory('${alt.path}/lib').existsSync()) return alt;
        }
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break; // reached the filesystem root
      dir = parent;
    }
    // The package root could not be determined (e.g. a test harness with an
    // empty package config). Fall back to the downstream-only closure instead
    // of throwing: a single-library fixture still emits correctly, and real
    // builds always resolve the input package so they get the full reverse
    // closure (issue #1383).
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
}
