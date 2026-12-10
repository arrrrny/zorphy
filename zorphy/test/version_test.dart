import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/version.dart';

/// The published package version and the constant a CLI banner prints are two
/// copies of one fact, and they drifted: `zorphy --version` answered `3.0.0`
/// while `pubspec.yaml` said `3.3.6`. This pair is the lock between them.
void main() {
  test('the package version constant matches pubspec.yaml', () {
    final pubspec = File('pubspec.yaml');
    expect(
      pubspec.existsSync(),
      isTrue,
      reason: 'run the suite from the package root',
    );
    final declared = RegExp(
      r'^version:\s*(\S+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec.readAsStringSync())?.group(1);

    expect(
      declared,
      isNotNull,
      reason: 'pubspec.yaml carries no top-level version: line',
    );
    expect(
      packageVersion,
      declared,
      reason:
          'bump both together: a published version whose CLI banner answers an '
          'older number is the drift this test exists to stop',
    );
  });

  test('the package version is a plain semantic version', () {
    expect(
      RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?$').hasMatch(packageVersion),
      isTrue,
      reason: 'got $packageVersion',
    );
  });
}
