import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/zorphy_cli.dart';

void main() {
  group('VersionChecker', () {
    group('checkForUpdateSync (version comparison)', () {
      test('major version bump is newer', () {
        final checker = VersionChecker(currentVersion: '1.9.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0'},
          },
        );
        expect(result.updateAvailable, isTrue);
        expect(result.latestVersion, equals('2.0.0'));
      });

      test('minor version bump is newer', () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.1.0'},
          },
        );
        expect(result.updateAvailable, isTrue);
      });

      test('patch version bump is newer', () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.1'},
          },
        );
        expect(result.updateAvailable, isTrue);
      });

      test('same version is not newer', () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0'},
          },
        );
        expect(result.updateAvailable, isFalse);
      });

      test('older version is not newer', () {
        final checker = VersionChecker(currentVersion: '2.1.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.0.0'},
          },
        );
        expect(result.updateAvailable, isFalse);
      });

      test('handles v-prefix in version string', () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': 'v2.1.0'},
          },
        );
        expect(result.updateAvailable, isTrue);
      });

      test('strips pre-release suffix for comparison', () {
        final checker = VersionChecker(currentVersion: '2.0.0');
        final result = checker.checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': '2.1.0-beta.1'},
          },
        );
        expect(result.updateAvailable, isTrue);
      });
    });

    group('checkForUpdate (with mock fetchJson)', () {
      test('reports newer version available', () async {
        final checker = VersionChecker(
          currentVersion: '1.9.0',
          fetchJson: _mockFetchJson({
            'latest': {'version': '2.0.0'},
            'versions': [
              {'version': '2.0.0'},
              {'version': '1.9.0'},
            ],
          }),
        );

        final result = await checker.checkForUpdate();
        expect(result.currentVersion, equals('1.9.0'));
        expect(result.latestVersion, equals('2.0.0'));
        expect(result.updateAvailable, isTrue);
      });

      test('reports already up to date', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          fetchJson: _mockFetchJson({
            'latest': {'version': '2.0.0'},
            'versions': [
              {'version': '2.0.0'},
            ],
          }),
        );

        final result = await checker.checkForUpdate();
        expect(result.updateAvailable, isFalse);
        expect(result.latestVersion, equals('2.0.0'));
      });

      test('handles network error gracefully', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          fetchJson: (url, {timeout}) async {
            throw SocketException('Connection refused');
          },
        );

        final result = await checker.checkForUpdate();
        expect(result.latestVersion, isNull);
        expect(result.updateAvailable, isFalse);
        expect(result.message, contains('Network error'));
      });

      test('handles malformed JSON response', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          fetchJson: (url, {timeout}) async => '{bad: data',
        );

        final result = await checker.checkForUpdate();
        expect(result.latestVersion, isNull);
        expect(result.message, contains('Failed to parse'));
      });

      test('falls back to versions list when latest field missing', () async {
        final checker = VersionChecker(
          currentVersion: '1.5.0',
          fetchJson: _mockFetchJson({
            'versions': [
              {'version': '2.0.0'},
              {'version': '1.9.0'},
              {'version': '1.5.0'},
            ],
          }),
        );

        final result = await checker.checkForUpdate();
        expect(result.latestVersion, equals('2.0.0'));
        expect(result.updateAvailable, isTrue);
      });

      test('skips prerelease versions in fallback', () async {
        final checker = VersionChecker(
          currentVersion: '1.9.0',
          fetchJson: _mockFetchJson({
            'versions': [
              {'version': '2.1.0-beta'},
              {'version': '2.0.0'},
            ],
          }),
        );

        final result = await checker.checkForUpdate();
        expect(result.latestVersion, equals('2.0.0'));
        expect(result.updateAvailable, isTrue);
      });

      test('passes correct URL to fetchJson', () async {
        String? capturedUrl;
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          fetchJson: (url, {timeout}) async {
            capturedUrl = url;
            return jsonEncode({
              'latest': {'version': '2.0.0'},
            });
          },
        );

        await checker.checkForUpdate();
        expect(capturedUrl, equals('https://pub.dev/api/packages/zorphy'));
      });
    });

    group('performUpdate', () {
      test('returns success when dart pub global activate succeeds', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          processRunner: (exe, args) async {
            expect(exe, equals('dart'));
            expect(args, contains('global'));
            expect(args, contains('activate'));
            expect(args, contains('zorphy'));
            return ProcessResult(0, 0, 'Activated zorphy 2.1.0', '');
          },
        );

        final result = await checker.performUpdate();
        expect(result.success, isTrue);
      });

      test('returns failure when dart pub global activate fails', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          processRunner: (exe, args) async {
            return ProcessResult(0, 1, '', 'Could not resolve package');
          },
        );

        final result = await checker.performUpdate();
        expect(result.success, isFalse);
        expect(result.exitCode, equals(1));
        expect(result.message, contains('Could not resolve'));
      });

      test('handles exception during process execution', () async {
        final checker = VersionChecker(
          currentVersion: '2.0.0',
          processRunner: (exe, args) async {
            throw ArgumentError('Command not found: $exe');
          },
        );

        final result = await checker.performUpdate();
        expect(result.success, isFalse);
        expect(result.message, contains('Failed to run'));
      });
    });

    group('UpdateCheckResult.toString', () {
      test('formats update available message', () {
        final result = UpdateCheckResult(
          currentVersion: '1.9.0',
          latestVersion: '2.0.0',
          updateAvailable: true,
          message: 'Update available: 1.9.0 → 2.0.0',
        );
        final output = result.toString();
        expect(output, contains('Current version:  1.9.0'));
        expect(output, contains('Latest version:   2.0.0'));
        expect(output, contains('newer version is available'));
      });

      test('formats up-to-date message', () {
        final result = UpdateCheckResult(
          currentVersion: '2.0.0',
          latestVersion: '2.0.0',
          updateAvailable: false,
          message: 'Already on the latest version.',
        );
        final output = result.toString();
        expect(output, contains('up to date'));
      });

      test('formats error when no latest version', () {
        final result = UpdateCheckResult(
          currentVersion: '2.0.0',
          updateAvailable: false,
          message: 'Network error',
        );
        final output = result.toString();
        expect(output, contains('Could not determine'));
      });
    });

    group('UpdateResult.toString', () {
      test('formats success message', () {
        final result = UpdateResult(
          success: true,
          newVersion: '2.1.0',
          message: 'Updated successfully',
        );
        final output = result.toString();
        expect(output, contains('Update successful'));
        expect(output, contains('2.1.0'));
      });

      test('formats failure message', () {
        final result = UpdateResult(
          success: false,
          exitCode: 1,
          message: 'Activation failed',
        );
        final output = result.toString();
        expect(output, contains('Update failed'));
        expect(output, contains('Exit code: 1'));
      });

      test('formats success without verifiable version', () {
        final result = UpdateResult(success: true, message: 'Update applied');
        final output = result.toString();
        expect(output, contains('Update successful'));
        expect(output, isNot(contains('New version')));
      });
    });
  });

  // Row-69 sweep-kill supplements: exact contract strings, the full version
  // comparison matrix, both update flows, and the default HTTP fetch.
  group('row 69 — checkForUpdate exact contract', () {
    test('update available message is exact and error-free', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: _mockFetchJson({
          'latest': {'version': '3.0.0'},
        }),
      );
      final r = await checker.checkForUpdate();
      expect(r.currentVersion, '2.0.0');
      expect(r.latestVersion, '3.0.0');
      expect(r.updateAvailable, isTrue);
      expect(r.message, 'Update available: 2.0.0 → 3.0.0');
      expect(r.statusCode, isNull);
      expect(r.stackTrace, isNull);
    });

    test('already-latest message is exact', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: _mockFetchJson({
          'latest': {'version': '2.0.0'},
        }),
      );
      expect(
        (await checker.checkForUpdate()).message,
        'Already on the latest version.',
      );
    });

    test('unparseable payload reports the async parse message', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: _mockFetchJson({'nothing': 'useful'}),
      );
      final r = await checker.checkForUpdate();
      expect(r.latestVersion, isNull);
      expect(r.updateAvailable, isFalse);
      expect(
        r.message,
        'Could not parse latest version from pub.dev response.',
      );
    });

    test('network error message embeds the api base url', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        apiBaseUrl: 'https://pub.example',
        fetchJson: (url, {timeout}) async {
          throw SocketException('Connection refused');
        },
      );
      expect(
        (await checker.checkForUpdate()).message,
        'Network error: Could not reach https://pub.example. '
        'Check your internet connection.',
      );
    });

    test('timeout exception uses the timeout branch', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async {
          throw TimeoutException('slow');
        },
      );
      final r = await checker.checkForUpdate();
      expect(r.message, startsWith('Request timed out: '));
      expect(r.message, contains('slow'));
      expect(r.stackTrace, isNull);
    });

    test('unexpected error embeds message and stack trace', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async {
          throw StateError('boom');
        },
      );
      final r = await checker.checkForUpdate();
      expect(
        r.message,
        'Unexpected error checking for update: Bad state: boom',
      );
      expect(r.stackTrace, isNotNull);
      expect(r.stackTrace, contains('version_checker_test.dart'));
    });

    test('a JSON list body fails the map cast into the generic branch', () {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        fetchJson: (url, {timeout}) async => '[1,2]',
      );
      return checker.checkForUpdate().then((r) {
        expect(r.message, startsWith('Unexpected error checking for update:'));
        expect(r.stackTrace, isNotNull);
      });
    });

    test('fetch seam receives the ten second timeout', () async {
      Duration? seen;
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        fetchJson: (url, {timeout}) async {
          seen = timeout;
          return '{"latest":{"version":"1.0.0"}}';
        },
      );
      await checker.checkForUpdate();
      expect(seen, const Duration(seconds: 10));
    });

    test('custom package and base url flow into the request URL', () async {
      String? url;
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        packageName: 'zorphy_dev',
        apiBaseUrl: 'https://pub.example',
        fetchJson: (u, {timeout}) async {
          url = u;
          return '{"latest":{"version":"1.1.0"}}';
        },
      );
      final r = await checker.checkForUpdate();
      expect(url, 'https://pub.example/api/packages/zorphy_dev');
      expect(r.updateAvailable, isTrue);
    });
  });

  group('row 69 — latest extraction fallbacks', () {
    Future<UpdateCheckResult> latestFrom(String body) => VersionChecker(
      currentVersion: '0.0.1',
      fetchJson: (url, {timeout}) async => body,
    ).checkForUpdate();

    test('non-map latest falls back to the versions list', () async {
      final r = await latestFrom(
        '{"latest":"str","versions":[{"version":"4.0.0"}]}',
      );
      expect(r.latestVersion, '4.0.0');
    });

    test('non-string latest version falls back', () async {
      final r = await latestFrom(
        '{"latest":{"version":7},"versions":[{"version":"5.0.0"}]}',
      );
      expect(r.latestVersion, '5.0.0');
    });

    test('empty latest version string falls back', () async {
      final r = await latestFrom(
        '{"latest":{"version":""},"versions":[{"version":"6.0.0"}]}',
      );
      expect(r.latestVersion, '6.0.0');
    });

    test('list junk entries are filtered out', () async {
      final r = await latestFrom(
        '{"versions":[{"version":"1.0.0"},"x",{"nope":1},{"version":""}]}',
      );
      expect(r.latestVersion, '1.0.0');
    });

    test('stable wins even over a higher prerelease', () async {
      final r = await latestFrom(
        '{"versions":[{"version":"2.0.0"},{"version":"3.0.0-beta"}]}',
      );
      expect(r.latestVersion, '2.0.0');
    });

    test('prerelease-only pools compare numerically', () async {
      final r = await latestFrom(
        '{"versions":[{"version":"2.0.0-beta.1"},'
        '{"version":"2.0.0-beta.10"}]}',
      );
      expect(r.latestVersion, '2.0.0-beta.10');
    });

    test('build-suffixed versions are not stable', () async {
      final r = await latestFrom(
        '{"versions":[{"version":"1.0.0"},{"version":"9.9.9+meta"}]}',
      );
      expect(r.latestVersion, '1.0.0');
    });

    test('build-suffix-only lists pool into the prerelease set', () async {
      final r = await latestFrom(
        '{"versions":[{"version":"2.0.0+1"},{"version":"2.5.0+2"}]}',
      );
      expect(r.latestVersion, '2.5.0+2');
    });

    test('empty and null pools report nothing', () async {
      expect(
        (await latestFrom('{"versions":[]}')).message,
        'Could not parse latest version from pub.dev response.',
      );
      expect(
        (await latestFrom('{"versions":{"a":1}}')).message,
        'Could not parse latest version from pub.dev response.',
      );
      expect(
        (await latestFrom('{"versions":[{"nope":true}]}')).message,
        'Could not parse latest version from pub.dev response.',
      );
    });
  });

  group('row 69 — sync check contract', () {
    test('messages mirror the async shapes with the short parse text', () {
      final checker = VersionChecker(currentVersion: '1.0.0');
      expect(
        checker.checkForUpdateSync(pubDevResponse: const {}).message,
        'Could not parse latest version.',
      );
      expect(
        checker
            .checkForUpdateSync(
              pubDevResponse: {
                'latest': {'version': '2.0.0'},
              },
            )
            .message,
        'Update available: 1.0.0 → 2.0.0',
      );
      expect(
        VersionChecker(currentVersion: '2.0.0')
            .checkForUpdateSync(
              pubDevResponse: {
                'latest': {'version': '2.0.0'},
              },
            )
            .message,
        'Already on the latest version.',
      );
    });
  });

  group('row 69 — version comparison matrix', () {
    bool newer(String current, String latest) =>
        VersionChecker(currentVersion: current)
            .checkForUpdateSync(
              pubDevResponse: {
                'latest': {'version': latest},
              },
            )
            .updateAvailable;

    test('numeric components compare major, minor, patch', () {
      expect(newer('2.0.0', '2.0.1'), isTrue);
      expect(newer('2.0.1', '2.0.0'), isFalse);
      expect(newer('2.0.0', '2.1.0'), isTrue);
      expect(newer('2.1.0', '2.0.0'), isFalse);
      expect(newer('2.0.0', '3.0.0'), isTrue);
      expect(newer('3.0.0', '2.0.0'), isFalse);
      expect(newer('2.0.0', '2.0.0'), isFalse);
    });

    test('missing components read as zero', () {
      expect(newer('1.2', '1.2.1'), isTrue);
      expect(newer('1.2.1', '1.2'), isFalse);
      expect(newer('1.2', '1.2'), isFalse);
    });

    test('leading v is stripped, interior v is not', () {
      expect(newer('v2.0.0', '2.0.0'), isFalse);
      expect(newer('2.0.0', 'v2.0.1'), isTrue);
      expect(newer('2.0.0', '2.0.0v'), isTrue);
    });

    test('unparseable sides fall back to string inequality', () {
      expect(newer('garbage', 'garbage'), isFalse);
      expect(newer('garbage', '1.0.0'), isTrue);
      expect(newer('1.0.0', 'garbage'), isTrue);
      expect(newer('2.0.0-beta.1', '1.9.9-beta.1'), isFalse);
    });

    test('build metadata is ignored', () {
      expect(newer('2.0.0', '2.0.0+build'), isFalse);
      expect(newer('1.0.0+build', '1.0.0+other'), isFalse);
      expect(newer('2.0.0+build-1', '2.0.0'), isFalse);
    });

    test('stable beats any prerelease of the same base', () {
      expect(newer('3.0.0-dev.8', '3.0.0'), isTrue);
      expect(newer('3.0.0', '3.0.0-dev.8'), isFalse);
      expect(newer('2.0.0-', '2.0.0'), isFalse);
    });

    test('prereleases compare numerically then lexically', () {
      expect(newer('1.0.0-beta.1', '1.0.0-beta.10'), isTrue);
      expect(newer('1.0.0-beta.10', '1.0.0-beta.1'), isFalse);
      expect(newer('1.0.0-alpha', '1.0.0-beta'), isTrue);
      expect(newer('1.0.0-dev', '1.0.0-alpha'), isFalse);
      expect(newer('1.0.0-beta.1', '1.0.0-beta.1'), isFalse);
    });

    test('mixed numeric and lexical identifiers read lexically', () {
      expect(newer('1.0.0-2', '1.0.0-dev'), isTrue);
      expect(newer('1.0.0-dev', '1.0.0-2'), isFalse);
    });

    test('longer prerelease identifier list wins on ties', () {
      expect(newer('1.0.0-beta.1', '1.0.0-beta.1.2'), isTrue);
      expect(newer('1.0.0-beta.1.2', '1.0.0-beta.1'), isFalse);
    });
  });

  group('row 69 — performUpdate contract', () {
    test('success message is exact and args pinned', () async {
      String? exe;
      List<String>? args;
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        packageName: 'zorphy_dev',
        processRunner: (e, a) async {
          exe = e;
          args = a;
          return ProcessResult(0, 0, 'ok', '');
        },
      );
      final r = await checker.performUpdate();
      expect(exe, 'dart');
      expect(args, ['pub', 'global', 'activate', 'zorphy_dev']);
      expect(r.success, isTrue);
      expect(r.exitCode, isNull);
      expect(r.newVersion, isNull);
      expect(r.stackTrace, isNull);
      expect(
        r.message,
        'Successfully updated zorphy_dev. '
        'Run `zorphy_cli --version` to verify.',
      );
    });

    test('nonzero exit embeds stderr verbatim', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async => ProcessResult(0, 65, '', 'boom\n'),
      );
      final r = await checker.performUpdate();
      expect(r.success, isFalse);
      expect(r.exitCode, 65);
      expect(r.message, '`dart pub global activate zorphy` failed.\nboom\n');
      expect(r.stackTrace, isNull);
    });

    test('process exception lands in the typed catch', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async {
          throw const ProcessException('dart', ['pub'], 'not found');
        },
      );
      final r = await checker.performUpdate();
      expect(r.success, isFalse);
      expect(r.message, startsWith('Failed to run update command: '));
      expect(r.message, contains('not found'));
      expect(r.stackTrace, isNotNull);
    });

    test('other exceptions land in the generic catch', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async {
          throw StateError('nope');
        },
      );
      final r = await checker.performUpdate();
      expect(r.success, isFalse);
      expect(r.message, 'Failed to run update command: Bad state: nope');
      expect(r.stackTrace, isNotNull);
    });
  });

  group('row 69 — performUpdateAndVerify contract', () {
    test('update failure short-circuits before verification', () async {
      final calls = <String>[];
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async {
          calls.add(e);
          return ProcessResult(0, 1, '', 'no');
        },
      );
      final r = await checker.performUpdateAndVerify();
      expect(calls, ['dart']);
      expect(r.success, isFalse);
      expect(r.exitCode, 1);
    });

    test('verified update reports the trimmed version', () async {
      final calls = <List<String>>[];
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async {
          calls.add([e, ...a]);
          if (e == 'dart') return ProcessResult(0, 0, '', '');
          return ProcessResult(0, 0, ' 3.1.0\n', '');
        },
      );
      final r = await checker.performUpdateAndVerify();
      expect(calls.length, 2);
      expect(calls[1], ['zorphy_cli', '--version']);
      expect(r.success, isTrue);
      expect(r.newVersion, '3.1.0');
      expect(r.message, 'Updated and verified. Running version: 3.1.0');
      expect(r.stackTrace, isNull);
    });

    test('failed verification still reports success', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async => e == 'dart'
            ? ProcessResult(0, 0, '', '')
            : ProcessResult(0, 2, '', ''),
      );
      final r = await checker.performUpdateAndVerify();
      expect(r.success, isTrue);
      expect(r.newVersion, isNull);
      expect(
        r.message,
        'Update applied but version verification failed. '
        'Run `zorphy_cli --version` to check manually.',
      );
    });

    test('verify exception keeps success and captures the trace', () async {
      final checker = VersionChecker(
        currentVersion: '2.0.0',
        processRunner: (e, a) async {
          if (e == 'dart') return ProcessResult(0, 0, '', '');
          throw StateError('gone');
        },
      );
      final r = await checker.performUpdateAndVerify();
      expect(r.success, isTrue);
      expect(r.newVersion, isNull);
      expect(
        r.message,
        'Update applied but could not verify. '
        'Run `zorphy_cli --version` to check.',
      );
      expect(r.stackTrace, isNotNull);
      expect(r.stackTrace, contains('version_checker_test.dart'));
    });
  });

  group('row 69 — default HTTP fetch against a local server', () {
    late HttpServer server;
    late String baseUrl;
    final seen = <HttpRequest>[];

    setUp(() async {
      seen.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      baseUrl = 'http://127.0.0.1:${server.port}';
      server.listen((request) {
        seen.add(request);
        if (request.uri.path == '/api/packages/zorphy') {
          request.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write('{"latest":{"version":"9.9.9"}}');
        } else {
          request.response
            ..statusCode = 404
            ..write('nope');
        }
        request.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('200 responses are decoded with zorphy browser headers', () async {
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: baseUrl,
      );
      final r = await checker.checkForUpdate();
      expect(r.latestVersion, '9.9.9');
      expect(r.updateAvailable, isTrue);
      expect(seen.single.uri.path, '/api/packages/zorphy');
      expect(
        seen.single.headers.value(HttpHeaders.userAgentHeader),
        'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.0',
      );
      expect(
        seen.single.headers.value(HttpHeaders.acceptHeader),
        'application/json',
      );
    });

    test(
      'non-200 responses raise the generic branch with the status',
      () async {
        final checker = VersionChecker(
          currentVersion: '1.0.0',
          apiBaseUrl: '$baseUrl/missing',
        );
        final r = await checker.checkForUpdate();
        expect(r.updateAvailable, isFalse);
        expect(r.message, startsWith('Unexpected error checking for update:'));
        expect(r.message, contains('status 404'));
      },
    );

    test('the http client closes its connections when done', () async {
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: baseUrl,
      );
      await checker.checkForUpdate();
      // The keep-alive connection must be gone once the fetch returns: the
      // client is force-closed in a finally block. Poll briefly because the
      // server observes the socket close asynchronously.
      for (var i = 0; i < 40 && server.connectionsInfo().total > 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(server.connectionsInfo().total, 0);
    });
  });
}

/// Helper: create a [FetchJsonFunction] that returns the given JSON map
/// encoded as a string.
FetchJsonFunction _mockFetchJson(Map<String, dynamic> json) {
  return (url, {timeout}) async => jsonEncode(json);
}
