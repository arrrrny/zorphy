// Paired test for zorphy/lib/src/cli/services/version_checker_hooks.dart
// (§3.9). This file is the test seam for the version checker: a single
// process-global callback invoked with the closed HTTP client. The seam is
// opt-in (null by default) and must be resettable so a test can't leak it.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/version_checker_hooks.dart';

void main() {
  tearDown(() => onClientClosed = null);

  test(
    'onClientClosed can be assigned, invoked with the client, and reset',
    () {
      HttpClient? received;
      onClientClosed = (client) => received = client;

      final client = HttpClient();
      onClientClosed!(client);

      expect(received, same(client));

      onClientClosed = null;
      expect(onClientClosed, isNull);
    },
  );

  test('replacing the seam drops the previous observer', () {
    var firstCalls = 0;
    var secondCalls = 0;
    onClientClosed = (client) => firstCalls++;
    onClientClosed = (client) => secondCalls++;

    onClientClosed!(HttpClient());

    expect(firstCalls, 0);
    expect(secondCalls, 1);
    onClientClosed = null;
  });
}
