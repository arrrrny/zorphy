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
