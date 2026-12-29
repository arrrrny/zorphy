// Pure version-resolution helpers extracted from VersionChecker.
///
// Part of version_checker.dart; see the facade for [VersionChecker] and its
// public update API.
part of 'version_checker.dart';

/// Static version-logic helpers moved out of [VersionChecker] to respect the
/// module LOC ceiling; they depend only on their arguments and the checker's
/// compile-time regex constants.
class _VersionCheckerInternal {
  static String? _extractLatestVersion(Map<String, dynamic> json) {
    // Try the 'latest' field first.
    final latest = json['latest'];
    if (latest is Map<String, dynamic>) {
      final version = latest['version'];
      if (version is String && version.isNotEmpty) {
        return version;
      }
    }
    // An expected shape mismatch (`latest` is not a map, or `version` is not
    // a string) falls through to the versions-list fallback.

    // Fallback: scan versions list for highest version
    final versions = json['versions'];
    // An empty list needs no guard: it yields no versions and the
    // method returns null either way.
    if (versions is List<dynamic>) {
      final allVersions = <String>[];
      for (final v in versions) {
        if (v is Map<String, dynamic>) {
          final version = v['version'];
          if (version is String && version.isNotEmpty) {
            allVersions.add(version);
          }
        }
      }

      if (allVersions.isEmpty) return null;

      // Separate stable and prerelease versions by semver, not by string
      // shape: build metadata (`2.0.0+1`) is not a prerelease, while a
      // `-dev.1` suffix is.
      final parsed = <(String, Version)>[
        for (final raw in allVersions)
          if (tryParseVersion(raw) case final Version version) (raw, version),
      ];
      if (parsed.isEmpty) return null;
      final stableVersions = parsed
          .where((entry) => entry.$2.preRelease.isEmpty)
          .toList();
      final prereleaseVersions = parsed
          .where((entry) => entry.$2.preRelease.isNotEmpty)
          .toList();

      // Select highest stable version, or highest prerelease if no stable
      final candidateVersions = stableVersions.isNotEmpty
          ? stableVersions
          : prereleaseVersions;

      if (candidateVersions.isEmpty) return null;

      // Find the highest version, reporting the raw string pub.dev served.
      var highest = candidateVersions.first;
      for (final entry in candidateVersions.skip(1)) {
        if (entry.$2 > highest.$2) {
          highest = entry;
        }
      }
      return highest.$1;
    }
    // An expected shape mismatch (`versions` is not a list) leaves nothing
    // left to scan.

    return null;
  }

  /// Compare two semantic versions. Returns true if [latest] is newer
  /// than [current].
  ///
  /// Comparison is [pub_semver]'s [Version.compareTo], so prerelease
  /// precedence follows semver §11: a prerelease of the same numeric base is
  /// OLDER than the stable release (`3.0.0-dev.8` < `3.0.0`).
  ///
  /// Build metadata is dropped before comparing (`3.0.0+1` and `3.0.0+2` are
  /// the same precedence): the semver spec says a build suffix never orders
  /// two versions, while `pub_semver`'s own [Version.compareTo] does order it
  /// (build always sorts after no build), so the precedence projection is
  /// explicit here.
  static bool _isNewer(String current, String latest) {
    final currentVersion = tryParseVersion(current);
    final latestVersion = tryParseVersion(latest);

    if (currentVersion == null || latestVersion == null) {
      return current != latest;
    }

    return _precedence(latestVersion) > _precedence(currentVersion);
  }

  /// [version] with its build metadata removed.
  static Version _precedence(Version version) => version.build.isEmpty
      ? version
      : Version(
          version.major,
          version.minor,
          version.patch,
          pre: version.preRelease.isEmpty ? null : version.preRelease.join('.'),
        );

  /// A leading `v`, tolerated in the CLI's shorthand versions.
  static final RegExp _leadingV = RegExp(r'^v');

  /// Splits a shorthand version into its numeric prefix and any suffix.
  static final RegExp _numericAndSuffix = RegExp(r'^(\d+(?:\.\d+)*)(.*)$');

  /// Parses [version] into a semver [Version], tolerating the CLI's shorthand:
  /// a leading `v` is stripped and missing numeric parts are padded with zero
  /// (`3.8` → `3.8.0`, `3.8-dev.1` → `3.8.0-dev.1`). Returns null when the text
  /// is not a version at all.
  static Version? tryParseVersion(String version) {
    final cleaned = version.trim().replaceFirst(_leadingV, '');
    final direct = _tryVersion(cleaned);
    if (direct != null) return direct;

    final match = _numericAndSuffix.firstMatch(cleaned);
    if (match == null) return null;
    final numeric = match.group(1)!.split('.');
    if (numeric.length >= 3) return null;
    final padded =
        '${[...numeric, ...List.filled(3 - numeric.length, '0')].join('.')}'
        '${match.group(2)}';
    return _tryVersion(padded);
  }

  static Version? _tryVersion(String text) {
    try {
      return Version.parse(text);
    } on FormatException {
      return null;
    }
  }

  /// The most response bytes this checker buffers.
  ///
  /// The real `/api/packages/zorphy` document is ~120 KB at 109 versions, so
  /// 1 MiB leaves ~8x headroom while bounding what a malformed or hostile
  /// response can make the CLI hold in memory.
  static const int maxResponseBytes = 1024 * 1024;
}
