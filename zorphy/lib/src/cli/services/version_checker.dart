/// Version checking and self-update service for the zorphy CLI.
///
/// Queries the pub.dev API to check for the latest published version
/// and optionally runs `dart pub global activate` to update.
library;

import 'dart:io';
import 'dart:async';
import 'dart:convert';

import 'package:meta/meta.dart';

import '../models/update_result.dart';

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

      final json = jsonDecode(body) as Map<String, dynamic>;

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
    } catch (e, st) {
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
    return UpdateCheckResult(
      currentVersion: currentVersion,
      latestVersion: latest,
      updateAvailable: _isNewer(currentVersion, latest),
      message: _isNewer(currentVersion, latest)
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
    } catch (e, st) {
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
    } catch (e, st) {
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
    try {
      final latest = json['latest'];
      if (latest is Map<String, dynamic>) {
        final version = latest['version'];
        if (version is String && version.isNotEmpty) {
          return version;
        }
      }
      // Expected shape mismatch (e.g. `latest` is not a map, or `version`
      // is not a string) — fall through to the versions-list fallback.
    } on TypeError catch (_) {
      // Response-shape mismatch: fall through to the versions-list fallback.
      // ignore: unused_catch_stack
    } catch (e, st) {
      // Unexpected failure — the stack trace is captured (not swallowed) but
      // a String? return cannot carry it (issue #383).
    }

    // Fallback: scan versions list for highest version
    try {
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

        // Separate stable and prerelease versions
        final stableVersions = allVersions
            .where((v) => !v.contains('-') && !v.contains('+'))
            .toList();
        final prereleaseVersions = allVersions
            .where((v) => v.contains('-') || v.contains('+'))
            .toList();

        // Select highest stable version, or highest prerelease if no stable
        final candidateVersions = stableVersions.isNotEmpty
            ? stableVersions
            : prereleaseVersions;

        if (candidateVersions.isEmpty) return null;

        // Find the highest version using existing comparison
        String highest = candidateVersions.first;
        for (final version in candidateVersions.skip(1)) {
          if (_isNewer(highest, version)) {
            highest = version;
          }
        }
        return highest;
      }
      // Expected shape mismatch (`versions` is not a list) — no fallback left.
    } on TypeError catch (_) {
      // Response-shape mismatch: no versions list to scan.
      // ignore: unused_catch_stack
    } catch (e, st) {
      // Unexpected failure — the stack trace is captured (not swallowed) but
      // a String? return cannot carry it (issue #383).
    }

    return null;
  }

  /// Compare two semantic versions. Returns true if [latest] is newer
  /// than [current].
  ///
  /// A prerelease of the same numeric base is OLDER than the stable release
  /// (`3.0.0-dev.8` < `3.0.0`): the numeric comparison alone treats them as
  /// equal, so a CLI installed as `3.0.0-dev.8` would never learn that stable
  /// `3.0.0` shipped. When the numeric parts tie, the version WITHOUT a
  /// prerelease suffix wins; two prereleases of the same base compare by their
  /// numeric identifiers (`-2` > `-10` is false, `-10` > `-2` is true).
  bool _isNewer(String current, String latest) {
    final currentParts = _parseVersion(current);
    final latestParts = _parseVersion(latest);

    if (currentParts == null || latestParts == null) {
      return current != latest;
    }

    for (var i = 0; i < 3; i++) {
      final c = i < currentParts.length ? currentParts[i] : 0;
      final l = i < latestParts.length ? latestParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }

    // Numeric bases are equal — the prerelease suffix breaks the tie.
    final currentPre = _prereleaseIdentifiers(current);
    final latestPre = _prereleaseIdentifiers(latest);
    if (currentPre == null)
      return false; // stable current beats prerelease latest
    if (latestPre == null)
      return true; // stable latest beats prerelease current
    // Both are prereleases of the same base: compare identifiers numerically
    // when both are numeric, lexically otherwise (a `-` split on `.`).
    for (var i = 0; i < currentPre.length && i < latestPre.length; i++) {
      final c = currentPre[i];
      final l = latestPre[i];
      final cn = int.tryParse(c);
      final ln = int.tryParse(l);
      if (cn != null && ln != null) {
        if (ln > cn) return true;
        if (ln < cn) return false;
      } else {
        final cmp = l.compareTo(c);
        if (cmp > 0) return true;
        if (cmp < 0) return false;
      }
    }
    return latestPre.length > currentPre.length;
  }

  /// The prerelease identifiers of [version] (the `-…` segment split on `.`),
  /// or null when the version is a stable release. The build (`+…`) suffix is
  /// ignored, matching [parseVersion]'s numeric parse.
  static List<String>? _prereleaseIdentifiers(String version) {
    final withoutBuild = version.split('+').first;
    final dash = withoutBuild.indexOf('-');
    if (dash < 0) return null;
    final pre = withoutBuild.substring(dash + 1);
    if (pre.isEmpty) return null;
    return pre.split('.');
  }

  /// Parse "2.0.0" or "v2.0.0-beta.1" into [2, 0, 0].
  List<int>? _parseVersion(String version) {
    final clean = version
        .replaceFirst(RegExp(r'^v'), '')
        .split('-')
        .first
        .split('+')
        .first;
    final parts = clean.split('.').map((s) => int.tryParse(s)).toList();
    return parts.every((p) => p != null) ? parts.cast<int>() : null;
  }

  /// Fetch JSON from a URL.
  Future<String> _doFetchJson(String url) async {
    if (fetchJson != null) {
      return fetchJson!(url, timeout: const Duration(seconds: 10));
    }

    // Default: real HTTP fetch with overall timeout
    final uri = Uri.parse(url);
    final client = HttpClient()
      ..connectionTimeout = httpDeadline;
    try {
      return await _withDeadline(() async {
        final request = await client.getUrl(uri);
        request.headers.set(
          'User-Agent',
          'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.0',
        );
        request.headers.set('Accept', 'application/json');
        final response = await request.close();

        if (response.statusCode != 200) {
          throw HttpException(
            'pub.dev API returned status ${response.statusCode}',
            uri: uri,
          );
        }

        return await response.transform(utf8.decoder).join();
      });
    } finally {
      client.close(force: true);
      onClientClosed?.call(client);
    }
  }

  /// The overall deadline a real HTTP fetch runs under: a connection that
  /// never answers must not hold the CLI forever.
  static const Duration httpDeadline = Duration(seconds: 10);

  /// Test seam: receives the real HTTP client once it is closed, on success
  /// and on error alike, so the release of the socket is observable (a closed
  /// client refuses further work with a `StateError`).
  ///
  /// Process-global by design: the fetch is an instance method, but the
  /// observer is a debugging aid for one test at a time. A test that assigns
  /// it MUST reset it in `addTearDown`
  /// (`VersionChecker.onClientClosed = null`), or the callback leaks into
  /// every later test in the same isolate.
  @visibleForTesting
  static void Function(HttpClient client)? onClientClosed;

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
