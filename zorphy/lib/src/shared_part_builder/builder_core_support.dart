part of '../shared_part_builder.dart';

class _BuilderCoreSupport {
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

  /// POSIX-ifies the path from [libDirPath] to [entityPath] (#1567).
  ///
  /// The old `p.posix.relative` forced POSIX interpretation, so Windows `\`
  /// separators were read as literal characters and the `AssetId` was wrong.
  /// Resolve with the style the paths actually carry (windows-style when they
  /// contain `\`, else the OS default) and re-emit POSIX `/`. On Windows this
  /// is the prescribed `p.posix.joinAll(p.split(p.relative(...)))`; the explicit
  /// style selection keeps the Windows branch correct and testable on a POSIX
  /// host, where the real filesystem never yields a `\` separator.
  static String _posixRelative(String entityPath, String libDirPath) {
    final windowsStyle = entityPath.contains(r'\') || libDirPath.contains(r'\');
    final ctx = windowsStyle ? p.windows : p.context;
    return p.posix.joinAll(
      ctx.split(ctx.relative(entityPath, from: libDirPath)),
    );
  }
}

/// The filesystem root of [packageName] as a normalized path, read from the
/// nearest `.dart_tool/package_config.json` walking up from the current
/// directory, or `null` when no config in the chain lists [packageName] with
/// a file root that has a `lib/` directory.
///
/// Single authoritative walk-up (#1582): the build graph
/// (`builder_core_graph.dart` `_packageRoot` fallback) and the emitter
/// (`shared_part_builder_emission.dart` `_filesystemRootFromCwd`) each carried
/// their own copy with different caps and return types; both now delegate
/// here. The path is returned with any trailing slash stripped and is not
/// canonicalized (matches the graph's previous contract), so callers can
/// build lib-relative paths directly. A config that will not parse is skipped
/// (not fatal) and the walk continues; a listed package root that exists but
/// has no `lib/` is skipped and the walk continues; a missing cwd (removed
/// mid-build) yields `null`.
String? findPackageConfigRoot(String packageName) {
  final Directory start;
  try {
    start = Directory.current;
  } on FileSystemException {
    // The build working directory was removed mid-build: there is no cwd to
    // walk up from, so there is no on-disk root to recover.
    return null;
  }
  var dir = start;
  while (true) {
    final configFile = File('${dir.path}/.dart_tool/package_config.json');
    if (configFile.existsSync()) {
      try {
        final config =
            jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
        for (final raw
            in (config['packages'] as List<dynamic>? ?? const <dynamic>[])) {
          if (raw is! Map<String, dynamic>) continue;
          if (raw['name'] != packageName) continue;
          final rootUri = raw['rootUri'];
          if (rootUri is! String) continue;
          // rootUri is relative to the directory holding package_config.json
          // (i.e. <dir>/.dart_tool/); try that and the directory itself so an
          // absolute or unusual rootUri still resolves (graph.dart #1439).
          final base = Uri.file('${dir.path}/.dart_tool/');
          for (final root in <Uri>[
            base.resolveUri(Uri.parse(rootUri)),
            Uri.file(dir.path).resolveUri(Uri.parse(rootUri)),
          ]) {
            if (root.scheme != 'file') {
              // asset:/other roots aren't dirs
              continue;
            }
            final path = root.toFilePath().replaceAll(RegExp(r'/+$'), '');
            if (Directory('$path/lib').existsSync()) return path;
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
