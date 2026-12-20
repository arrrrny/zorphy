import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/version_checker.dart';
import 'package:zorphy/src/cli/services/version_checker_hooks.dart';

VersionChecker _checker({
  String current = '3.8.3',
  FetchJsonFunction? fetch,
  RunProcessFunction? run,
}) => VersionChecker(
  currentVersion: current,
  fetchJson: fetch,
  processRunner: run,
);

ProcessResult _result(int code, {String stdout = '', String stderr = ''}) =>
    ProcessResult(0, code, stdout, stderr);

void main() {
  group('checkForUpdate', () {
    test('a newer latest version reports an update', () async {
      String? seenUrl;
      final checker = _checker(
        fetch: (url, {timeout}) async {
          seenUrl = url;
          return '{"latest": {"version": "9.9.9"}}';
        },
      );
      final result = await checker.checkForUpdate();
      expect(seenUrl, 'https://pub.dev/api/packages/zorphy');
      expect(result.currentVersion, '3.8.3');
      expect(result.latestVersion, '9.9.9');
      expect(result.updateAvailable, isTrue);
      expect(result.message, 'Update available: 3.8.3 → 9.9.9');
    });

    test('the same or an older latest version reports no update', () async {
      final checker = _checker(
        fetch: (url, {timeout}) async => '{"latest": {"version": "3.8.3"}}',
      );
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, 'Already on the latest version.');
    });

    test('an unparseable latest version is reported', () async {
      final checker = _checker(
        fetch: (url, {timeout}) async => '{"latest": {"version": 42}}',
      );
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.latestVersion, isNull);
      expect(
        result.message,
        'Could not parse latest version from pub.dev response.',
      );
    });

    test('a SocketException is reported as a network error', () async {
      final checker = _checker(
        fetch: (url, {timeout}) async => throw const SocketException('down'),
      );
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Network error'));
      expect(result.message, contains('https://pub.dev'));
    });

    test('a FormatException is reported as a parse failure', () async {
      final checker = _checker(fetch: (url, {timeout}) async => 'not json');
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, startsWith('Failed to parse pub.dev response'));
    });

    test('a TimeoutException is reported', () async {
      final checker = _checker(
        fetch: (url, {timeout}) async => throw TimeoutException('slow'),
      );
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, startsWith('Request timed out'));
    });

    test('any other error is reported with its stack trace', () async {
      final checker = _checker(
        fetch: (url, {timeout}) async => throw StateError('boom'),
      );
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Unexpected error'));
      expect(result.stackTrace, isNotNull);
    });

    test('a JSON list body is a parse failure, not a crash', () async {
      final checker = _checker(fetch: (url, {timeout}) async => '[1,2]');
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, startsWith('Failed to parse pub.dev response'));
      expect(result.message, isNot(contains('TypeError')));
    });

    test('a JSON null body is a parse failure, not a crash', () async {
      final checker = _checker(fetch: (url, {timeout}) async => 'null');
      final result = await checker.checkForUpdate();
      expect(result.updateAvailable, isFalse);
      expect(result.message, startsWith('Failed to parse pub.dev response'));
    });
  });

  group('checkForUpdateSync', () {
    test('an update is reported asynchronously', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '1.0.1'},
        },
      );
      expect(result.latestVersion, '1.0.1');
      expect(result.updateAvailable, isTrue);
      expect(result.message, 'Update available: 1.0.0 → 1.0.1');
    });

    test('a missing latest version is reported', () {
      final result = _checker().checkForUpdateSync(pubDevResponse: {});
      expect(result.updateAvailable, isFalse);
      expect(result.message, 'Could not parse latest version.');
    });

    test('the versions list is the fallback', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '0.9.0'},
            {'version': '2.0.0'},
            {'version': '1.5.0'},
          ],
        },
      );
      expect(result.latestVersion, '2.0.0');
      expect(result.updateAvailable, isTrue);
    });

    test('an empty latest version string falls back', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': ''},
          'versions': [
            {'version': '1.2.0'},
          ],
        },
      );
      expect(result.latestVersion, '1.2.0');
    });

    test('a non-map latest falls back', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': 'nope',
          'versions': [
            {'version': '1.3.0'},
          ],
        },
      );
      expect(result.latestVersion, '1.3.0');
    });

    test('a latest map without a version falls back to the versions list', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'latest': <String, dynamic>{},
          'versions': [
            {'version': '1.2.0'},
          ],
        },
      );
      expect(result.latestVersion, '1.2.0');
      expect(result.updateAvailable, isTrue);
    });

    test('a stable version wins over a numerically higher prerelease', () {
      final result = _checker(current: '1.0.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '1.1.0'},
            {'version': '2.0.0-dev.1'},
          ],
        },
      );
      expect(result.latestVersion, '1.1.0');
    });

    test('with no stable version the highest prerelease wins', () {
      final result = _checker(current: '0.1.0').checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '3.0.0-dev.1'},
            {'version': '3.0.0-dev.2'},
          ],
        },
      );
      expect(result.latestVersion, '3.0.0-dev.2');
    });

    test('an empty versions list is unparseable', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {'versions': <dynamic>[]},
      );
      expect(result.latestVersion, isNull);
    });

    test('a versions entry with no usable version is unparseable', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            'x',
            {'version': 3},
            {'version': ''},
          ],
        },
      );
      expect(result.latestVersion, isNull);
    });

    test('a non-list versions value is unparseable', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {'versions': 'nope'},
      );
      expect(result.latestVersion, isNull);
    });
  });

  group('version comparison', () {
    bool newer(String current, String latest) => _checker(current: current)
        .checkForUpdateSync(
          pubDevResponse: {
            'latest': {'version': latest},
          },
        )
        .updateAvailable;

    test('numeric parts compare left to right', () {
      expect(newer('3.8.3', '3.8.4'), isTrue);
      expect(newer('3.8.3', '3.9.0'), isTrue);
      expect(newer('3.8.3', '4.0.0'), isTrue);
      expect(newer('3.8.3', '3.8.2'), isFalse);
      expect(newer('3.8.3', '3.8.3'), isFalse);
    });

    test('a missing numeric part is zero', () {
      expect(newer('3.8', '3.8.1'), isTrue);
      expect(newer('3.8.3', '3.8'), isFalse);
    });

    test('a stable release beats its prerelease', () {
      expect(newer('3.0.0-dev.8', '3.0.0'), isTrue);
      expect(newer('3.0.0', '3.0.0-dev.8'), isFalse);
    });

    test('prerelease identifiers compare numerically when both parse', () {
      expect(newer('3.0.0-dev.2', '3.0.0-dev.10'), isTrue);
      expect(newer('3.0.0-dev.10', '3.0.0-dev.2'), isFalse);
    });

    test('prerelease identifiers compare lexically otherwise', () {
      expect(newer('3.0.0-alpha', '3.0.0-beta'), isTrue);
      expect(newer('3.0.0-beta', '3.0.0-alpha'), isFalse);
    });

    test('a longer prerelease with the same prefix is newer', () {
      expect(newer('3.0.0-dev', '3.0.0-dev.1'), isTrue);
      expect(newer('3.0.0-dev.1', '3.0.0-dev'), isFalse);
    });

    test('a leading v and a build suffix are ignored', () {
      expect(newer('v3.0.0', '3.0.1'), isTrue);
      expect(newer('3.0.0+1', '3.0.0+2'), isFalse);
    });

    test('build metadata never orders two versions', () {
      expect(newer('1.0.0+1', '1.0.0'), isFalse);
      expect(newer('1.0.0', '1.0.0+1'), isFalse);
      expect(newer('1.0.0+1', '1.0.1'), isTrue);
    });

    test('a stable version with build metadata projects to its base', () {
      expect(newer('3.0.0+1', '3.0.0+2'), isFalse);
      expect(newer('3.0.0+2', '3.0.0+1'), isFalse);
      expect(newer('3.0.0+1', '3.0.1'), isTrue);
      expect(newer('3.0.1', '3.0.0+1'), isFalse);
    });

    test('a prerelease with build metadata keeps its prerelease', () {
      expect(newer('3.0.0-dev.1+1', '3.0.0-dev.1'), isFalse);
      expect(newer('3.0.0-dev.1', '3.0.0-dev.1+1'), isFalse);
      expect(newer('3.0.0-dev.1+1', '3.0.0-dev.2'), isTrue);
      expect(newer('3.0.0-dev.1+1', '3.0.0'), isTrue);
      expect(newer('3.0.0', '3.0.0-dev.1+1'), isFalse);
    });

    test('numeric prerelease identifiers sort below alphanumeric ones', () {
      // Semver §11: a numeric identifier always has lower precedence than an
      // alphanumeric one, at the same position.
      expect(newer('1.0.0-2', '1.0.0-alpha'), isTrue);
      expect(newer('1.0.0-alpha', '1.0.0-2'), isFalse);
    });

    test('an unparseable version falls back to inequality', () {
      expect(newer('not-a-version', 'other'), isTrue);
      expect(newer('not-a-version', 'not-a-version'), isFalse);
      expect(newer('3.8.3', 'bad'), isTrue);
    });
  });

  group('performUpdate', () {
    test('a zero exit is a success and runs the activate command', () async {
      final calls = <String>[];
      final checker = _checker(
        run: (executable, args) async {
          calls.add('$executable ${args.join(' ')}');
          return _result(0);
        },
      );
      final result = await checker.performUpdate();
      expect(calls, ['dart pub global activate zorphy']);
      expect(result.success, isTrue);
      expect(result.message, contains('Successfully updated zorphy'));
    });

    test('a nonzero exit carries the code and stderr', () async {
      final checker = _checker(
        run: (executable, args) async => _result(2, stderr: 'denied'),
      );
      final result = await checker.performUpdate();
      expect(result.success, isFalse);
      expect(result.exitCode, 2);
      expect(result.message, contains('denied'));
    });

    test('a ProcessException is reported', () async {
      final checker = _checker(
        run: (executable, args) async =>
            throw ProcessException('dart', const [], 'missing'),
      );
      final result = await checker.performUpdate();
      expect(result.success, isFalse);
      expect(result.message, contains('Failed to run update command'));
      expect(result.stackTrace, isNotNull);
    });

    test('any other error is reported', () async {
      final checker = _checker(
        run: (executable, args) async => throw StateError('boom'),
      );
      final result = await checker.performUpdate();
      expect(result.success, isFalse);
      expect(result.message, contains('Failed to run update command'));
    });
  });

  group('performUpdateAndVerify', () {
    test('a failed update is returned as-is', () async {
      final checker = _checker(run: (executable, args) async => _result(1));
      final result = await checker.performUpdateAndVerify();
      expect(result.success, isFalse);
      expect(result.exitCode, 1);
    });

    test('a successful verify reports the new version', () async {
      final calls = <String>[];
      final checker = _checker(
        run: (executable, args) async {
          calls.add('$executable ${args.join(' ')}');
          if (executable == 'zorphy_cli') return _result(0, stdout: '9.9.9\n');
          return _result(0);
        },
      );
      final result = await checker.performUpdateAndVerify();
      expect(calls, [
        'dart pub global activate zorphy',
        'zorphy_cli --version',
      ]);
      expect(result.success, isTrue);
      expect(result.newVersion, '9.9.9');
      expect(result.message, contains('Updated and verified'));
    });

    test('a failing verify keeps the update but says so', () async {
      final checker = _checker(
        run: (executable, args) async =>
            executable == 'zorphy_cli' ? _result(3) : _result(0),
      );
      final result = await checker.performUpdateAndVerify();
      expect(result.success, isTrue);
      expect(result.message, contains('verification failed'));
    });

    test('a throwing verify keeps the update but says so', () async {
      final checker = _checker(
        run: (executable, args) async =>
            executable == 'zorphy_cli' ? throw StateError('boom') : _result(0),
      );
      final result = await checker.performUpdateAndVerify();
      expect(result.success, isTrue);
      expect(result.message, contains('could not verify'));
      expect(result.stackTrace, isNotNull);
    });
  });

  group('fallback scan and HTTP edges', () {
    test('an empty version string is not a candidate', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': ''},
          ],
        },
      );
      expect(result.latestVersion, isNull);
      expect(result.message, contains('Could not parse'));
    });

    test('an empty versions list is no fallback', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {'versions': <dynamic>[]},
      );
      expect(result.latestVersion, isNull);
    });

    test('a build-suffixed version is stable, not a prerelease', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '1.0.0'},
            {'version': '2.0.0+1'},
          ],
        },
      );
      // Build metadata does not order a version below a stable release: under
      // semver `2.0.0+1` is `2.0.0` with an ignored build suffix, so it is the
      // highest stable candidate.
      expect(result.latestVersion, '2.0.0+1');
    });

    test('a build-only version list still yields the prerelease', () {
      final result = _checker().checkForUpdateSync(
        pubDevResponse: {
          'versions': [
            {'version': '2.0.0+1'},
          ],
        },
      );
      expect(result.latestVersion, '2.0.0+1');
    });

    test('multi-character prerelease identifiers compare as whole strings', () {
      final result = _checker(current: '1.0.0-2').checkForUpdateSync(
        pubDevResponse: {
          'latest': {'version': '1.0.0-10'},
        },
      );
      expect(result.updateAvailable, isTrue);
    });

    test('an injected fetcher receives the ten-second budget', () async {
      Duration? seen;
      final checker = _checker(
        fetch: (url, {timeout}) async {
          seen = timeout;
          return '{"latest": {"version": "3.8.4"}}';
        },
      );
      final result = await checker.checkForUpdate();
      expect(result.latestVersion, '3.8.4');
      expect(seen, const Duration(seconds: 10));
    });

    test('the real HTTP path sends pub.dev headers and parses', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      String? userAgent;
      String? accept;
      server.listen((request) async {
        userAgent = request.headers.value('user-agent');
        accept = request.headers.value('accept');
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"latest": {"version": "9.9.9"}}');
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      expect(result.latestVersion, '9.9.9');
      expect(userAgent, 'zorphy/1.0.0');
      expect(accept, 'application/json');
    });

    test('a slow but answering server is not timed out', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"latest": {"version": "9.9.9"}}');
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      // A negative deadline would fire before the server answers.
      expect(result.latestVersion, '9.9.9');
    });

    test('a server that never answers hits the ten-second deadline', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final held = <HttpRequest>[];
      server.listen(held.add);
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Request timed out'));
      expect(result.message, contains('10 seconds'));
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('the HTTP client is closed on success and on error', () async {
      var closed = 0;
      onClientClosed = (client) {
        closed++;
        // A closed client refuses further work; an unclosed one would not.
        expect(
          () => client.getUrl(Uri.parse('http://127.0.0.1:1/')),
          throwsStateError,
        );
      };
      addTearDown(() => onClientClosed = null);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var fail = false;
      server.listen((request) async {
        if (fail) {
          request.response.statusCode = 500;
        } else {
          request.response.write('{"latest": {"version": "9.9.9"}}');
        }
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      await checker.checkForUpdate();
      fail = true;
      await checker.checkForUpdate();

      expect(closed, 2);
    });

    test('a non-200 answer is an unexpected error naming the status', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = 500;
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('Unexpected error'));
      expect(result.message, contains('500'));
    });

    test('invalid UTF-8 in the response is decoded leniently', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.add([
          ...utf8.encode('{"latest": {"version": "9.9.9"}, "note": "'),
          0xff,
          ...utf8.encode('"}'),
        ]);
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      expect(result.latestVersion, '9.9.9');
      expect(result.updateAvailable, isTrue);
    });

    test('a response over the size cap is refused', () async {
      // Pinned literally: the cap is public API, but a test that reads it from
      // the implementation could never fail before it exists.
      const cap = 1024 * 1024;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.write('{"latest": {"version": "9.9.9"}, "pad": "');
        request.response.write('x' * cap);
        request.response.write('"}');
        await request.response.close();
      });
      final checker = VersionChecker(
        currentVersion: '1.0.0',
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      );

      final result = await checker.checkForUpdate();

      expect(result.updateAvailable, isFalse);
      expect(result.message, contains('exceeds'));
      expect(result.message, contains('$cap'));
    });
  });
}
