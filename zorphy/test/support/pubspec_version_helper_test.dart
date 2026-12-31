import 'dart:io';

import 'package:test/test.dart';

import 'pubspec_version_helper.dart';

void main() {
  test('reads the zorphy version and SDK constraint from pubspec.yaml', () {
    // Assert against the pubspec itself (read independently here) instead of
    // hardcoded literals that drift on every release bump — the helper's own
    // reason to exist. A release bump cannot stale this test.
    final yaml = File('pubspec.yaml').readAsStringSync();
    final declaredVersion = RegExp(
      r'^version:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(yaml)!;
    final declaredSdk = RegExp(
      r'^\s*sdk:\s*"?([^"\n]+?)"?\s*$',
      multiLine: true,
    ).firstMatch(yaml)!;

    expect(pubspecVersion, declaredVersion.group(1));
    expect(sdkConstraint, declaredSdk.group(1));
    // shape sanity: a real semver and a real SDK range
    expect(pubspecVersion, matches(RegExp(r'^\d+\.\d+\.\d+')));
    expect(sdkConstraint, startsWith('>=3.'));
  });

  test('the reader fails closed on a package-less directory', () {
    // Under `dart test` Platform.script is the kernel dill in a temp runner
    // dir, so moving Directory.current to a bare temp dir leaves BOTH walk-up
    // starts outside any `name: zorphy` pubspec — the documented fail-closed
    // StateError, not a silent fallback.
    final previous = Directory.current;
    final tmp = Directory.systemTemp.createTempSync('pubspec_helper_none');
    addTearDown(() {
      Directory.current = previous;
      tmp.deleteSync(recursive: true);
    });
    Directory.current = tmp.path;
    expect(
      () => pubspecVersion,
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('could not locate the zorphy pubspec.yaml'),
        ),
      ),
    );
  });
}
