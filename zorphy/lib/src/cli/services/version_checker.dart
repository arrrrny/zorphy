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

part 'version_checker_internal.dart';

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

      final latest = _VersionCheckerInternal._extractLatestVersion(json);
      if (latest == null) {
        return UpdateCheckResult(
          currentVersion: currentVersion,
          updateAvailable: false,
          message: 'Could not parse latest version from pub.dev response.',
        );
      }

      final available = _VersionCheckerInternal._isNewer(
        currentVersion,
        latest,
      );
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
    final latest = _VersionCheckerInternal._extractLatestVersion(
      pubDevResponse,
    );
    if (latest == null) {
      return UpdateCheckResult(
        currentVersion: currentVersion,
        updateAvailable: false,
        message: 'Could not parse latest version.',
      );
    }
    final available = _VersionCheckerInternal._isNewer(currentVersion, latest);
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
              'Run `zorphy --version` to verify.',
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

    // Verify by running zorphy --version
    try {
      final verifyResult = await _runProcess('zorphy', ['--version']);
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
              'Run `zorphy --version` to check manually.',
        );
      }
    } on Object catch (e, st) {
      // Boundary fallback: a failed verification still reports the applied
      // update as a result.
      return UpdateResult(
        success: true,
        message:
            'Update applied but could not verify. '
            'Run `zorphy --version` to check.',
        stackTrace: st.toString(),
      );
    }
  }

  /// Parses [version] into a semver [Version], tolerating the CLI's shorthand:
  /// a leading `v` is stripped and missing numeric parts are padded with zero
  /// (`3.8` → `3.8.0`, `3.8-dev.1` → `3.8.0-dev.1`). Returns null when the text
  /// is not a version at all.
  static Version? tryParseVersion(String version) =>
      _VersionCheckerInternal.tryParseVersion(version);

  /// The most response bytes this checker buffers.
  ///
  /// The real `/api/packages/zorphy` document is ~120 KB at 109 versions, so
  /// 1 MiB leaves ~8x headroom while bounding what a malformed or hostile
  /// response can make the CLI hold in memory.
  static const int maxResponseBytes = _VersionCheckerInternal.maxResponseBytes;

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
          if (buffer.length + chunk.length >
              _VersionCheckerInternal.maxResponseBytes) {
            throw HttpException(
              'pub.dev API response exceeds ${_VersionCheckerInternal.maxResponseBytes} bytes',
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
