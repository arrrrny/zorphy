/// Version checking and self-update service for the zorphy CLI.
///
/// Queries the pub.dev API to check for the latest published version
/// and optionally runs `dart pub global activate` to update.
library;

import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:pub_semver/pub_semver.dart';

import '../models/update_result.dart';
import 'version_checker_hooks.dart';

/// Functional type for fetching JSON from a URL.
/// Returns the response body as a string, or throws on network/HTTP errors.
/// Used to allow injecting a mock in tests without implementing HttpClientResponse.
typedef FetchJsonFunction = Future<String> Function(
  String url, {
  Duration? timeout,
});

/// Functional type for running a subprocess.
typedef RunProcessFunction = Future<ProcessResult> Function(
  String executable,
  List<String> args,
);

/// Service that checks the latest published version of zorphy on pub.dev
/// and can perform a self-update via `dart pub global activate`.
class VersionChecker {
  /// The current CLI version (from the _version constant).
  final String currentVersion;

  /// The package name on pub.dev.
  final String packageName;

  /// The pub.dev API URL template.
  final String apiBaseUrl;

  /// Overrideable JSON fetcher for testing. Defaults to real HTTP.
  final FetchJsonFunction? fetchJson;

  /// Overrideable process runner for testing. Defaults to real Process.run.
  final RunProcessFunction? processRunner;

  VersionChecker({
    required this.currentVersion,
    this.packageName = 'zorphy',
    this.apiBaseUrl = 'https://pub.dev',
    this.fetchJson,
    this.processRunner,
  });

  /// Check the latest published version on pub.dev.
  ///
  /// Returns an [UpdateCheckResult] with version comparison info.
  Future<UpdateCheckResult> checkForUpdate() async {
    final url = '$apiBaseUrl/api/packages/$packageName';

    try {
      final body = await _doFetchJson(url);

      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw FormatException(
          'pub.dev response is not a JSON object: ${decoded.runtimeType}',
        );
      }
      final json = decoded;

      final latest = _extractLatestVersion(json);
      if (latest == null) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          updateAvailable: false,
          message: 'Could not parse latest version from pub.dev response.',
        );
      }

      final available = _isNewer(currentVersion, latest);
      final msg = available
          ? 'Update available: $currentVersion → $latest'
          : 'Already on the latest version.';

      return UpdateCheckResult(
        currentVersion: currentVersion,
        latestVersion: latest,
        updateAvailable: available,
        message: msg,
      );
    } on SocketException {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message:
            'Network error: Could not reach $apiBaseUrl. '
            'Check your internet connection.',
      );
    } on FormatException catch (e) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message: 'Failed to parse pub.dev response: $e',
      );
    } on TimeoutException catch (e) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message: 'Request timed out: $e',
      );
    } on Object catch (e, st) {
      // Boundary fallback: an unexpected failure is reported as a result,
      // never thrown from a CLI command.
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message: 'Unexpected error checking for update: $e',
        stackTrace: st.toString(),
      );
    }
  }

  /// Synchronous version of checkForUpdate for unit testing version
  /// comparison logic directly from a JSON map.
  ///
  /// Not intended for production use — only for tests.
  UpdateCheckResult checkForUpdateSync({
    required Map<String, dynamic> pubDevResponse,
  }) {
    final latest = _extractLatestVersion(pubDevResponse);
    if (latest == null) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message: 'Could not parse latest version.',
      );
    }
    final available = _isNewer(currentVersion, latest);
    return UpdateCheckResult(
      currentVersion: currentVersion,
      latestVersion: latest,
      updateAvailable: available,
      message: available
          ? 'Update available: $currentVersion → $latest'
          : 'Already on the latest version.',
    );
  }

  /// Perform the self-update by running `dart pub global activate`.
  Future<UpdateResult> performUpdate() async {
    try {
      final result = await _runProcess('dart', [
        'pub',
        'global',
        'activate',
        packageName,
      ]);

      if (result.exitCode == 0) {
        return UpdateResult(
          success: true,
          message:
              'Successfully updated $packageName. '
              'Run `zorphy_cli --version` to verify.',
        );
      } else {
        return UpdateResult(
          success: false,
          exitCode: result.exitCode,
          message:
              '`dart pub global activate $packageName` failed.\n'
              '${result.stderr}',
        );
      }
    } on ProcessException catch (e, st) {
      return UpdateResult(
        success: false,
        message: 'Failed to run update command: $e',
        stackTrace: st.toString(),
      );
    } on Object catch (e, st) {
      // Boundary fallback: the update command reports any failure as a result.
      return UpdateResult(
        success: false,
        message: 'Failed to run update command: $e',
        stackTrace: st.toString(),
      );
    }
  }

  /// Perform the update and verify the new version.
  Future<UpdateResult> performUpdateAndVerify() async {
    final updateResult = await performUpdate();
    if (!updateResult.success) return updateResult;

    // Verify by running zorphy_cli --version
    try {
      final verifyResult = await _runProcess('zorphy_cli', ['--version']);
      if (verifyResult.exitCode == 0) {
        final newVersion = verifyResult.stdout.toString().trim();
        return UpdateResult(
          success: true,
          newVersion: newVersion,
          message: 'Updated and verified. Running version: $newVersion',
        );
      } else {
        return UpdateResult(
          success: true,
          message:
              'Update applied but version verification failed. '
              'Run `zorphy_cli --version` to check manually.',
        );
      }
    } on Object catch (e, st) {
      // Boundary fallback: a failed verification still reports the applied
      // update as a result.
      return UpdateResult(
        success: true,
        message:
            'Update applied but could not verify. '
            'Run `zorphy_cli --version` to check.',
        stackTrace: st.toString(),
      );
    }
  }

  /// Extract the latest stable version from the pub.dev API response JSON.
  String? _extractLatestVersion(Map<String, dynamic> json) {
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
  bool _isNewer(String current, String latest) {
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

  /// Fetch JSON from a URL.
  Future<String> _doFetchJson(String url) async {
    if (fetchJson != null) {
      return fetchJson!(url, timeout: const Duration(seconds: 10));
    }

    // Default: real HTTP fetch with overall timeout
    final uri = Uri.parse(url);
    final client = HttpClient()..connectionTimeout = httpDeadline;
    try {
      return await _withDeadline(() async {
        final request = await client.getUrl(uri);
        request.headers.set('User-Agent', 'zorphy/$currentVersion');
        request.headers.set('Accept', 'application/json');
        final response = await request.close();

        if (response.statusCode != 200) {
          throw HttpException(
            'pub.dev API returned status ${response.statusCode}',
            uri: uri,
          );
        }

        final bytes = await response.fold<List<int>>(<int>[], (buffer, chunk) {
          if (buffer.length + chunk.length > maxResponseBytes) {
            throw HttpException(
              'pub.dev API response exceeds $maxResponseBytes bytes',
              uri: uri,
            );
          }
          buffer.addAll(chunk);
          return buffer;
        });
        // Lenient decoding: a stray invalid byte must not fail the whole
        // update check, it becomes U+FFFD.
        return utf8.decode(bytes, allowMalformed: true);
      });
    } finally {
      client.close(force: true);
      onClientClosed?.call(client);
    }
  }

  /// The overall deadline a real HTTP fetch runs under: a connection that
  /// never answers must not hold the CLI forever.
  static const Duration httpDeadline = Duration(seconds: 10);

  /// Runs [body] under [httpDeadline], turning the expiry into the documented
  /// [TimeoutException] instead of a bare `TimeoutException` the caller cannot
  /// read.
  static Future<T> _withDeadline<T>(Future<T> Function() body) =>
      body().timeout(
        httpDeadline,
        onTimeout: () {
          throw TimeoutException(
            'HTTP request timed out after ${httpDeadline.inSeconds} seconds',
          );
        },
      );

  /// Run a subprocess.
  Future<ProcessResult> _runProcess(
    String executable,
    List<String> args,
  ) async {
    if (processRunner != null) {
      return processRunner!(executable, args);
    }

    return Process.run(
      executable,
      args,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }
}
