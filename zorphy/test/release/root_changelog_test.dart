// The root CHANGELOG is the release index for the monorepo (arrrrny/zorphy#999).
//
// It must read top-down: the file's own title first, then one entry per shipped
// package version, newest first. A release that bumps a package without adding
// its root line leaves the index lying about what shipped, so this gate fails
// on a package version that has no root entry.

import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under the
/// root.
final Directory _packageDir = Directory('${Directory.current.path}/..');
final String _repoRoot = _packageDir.resolveSymbolicLinksSync();

String _versionOf(String package) {
  final yaml = loadYaml(_read('$package/pubspec.yaml')) as YamlMap;
  return yaml['version'] as String;
}

final RegExp _releaseHeading = RegExp(r'^## \[([^\]]+)\]', multiLine: true);

List<String> _releaseVersions(String changelog) => [
  for (final match in _releaseHeading.allMatches(changelog)) match.group(1)!,
];

/// The text of one `## [version]` section: from its heading to the next `## `
/// heading (or end of file).
String _entryFor(String changelog, String version) {
  final start = RegExp(
    r'^## \[' + RegExp.escape(version) + r'\]',
    multiLine: true,
  ).firstMatch(changelog);
  expect(start, isNotNull, reason: 'no [$version] entry in the root changelog');
  final rest = changelog.substring(start!.end);
  final next = RegExp(r'^## \[', multiLine: true).firstMatch(rest);
  return next == null ? rest : rest.substring(0, next.start);
}

/// Compares two release versions by SemVer precedence: the numeric core first,
/// then a prerelease before its release (`3.0.0-dev.2` < `3.0.0`), and a
/// prerelease compared component-wise so `3.0.0-dev.9` sorts before
/// `3.0.0-dev.10`. `pub_semver` implements the precedence rules exactly;
/// `Version.parse` throws on a heading that is not a version, so
/// `## [Unreleased]` fails loudly instead of being silently misordered.
int _compareVersions(String a, String b) =>
    Version.parse(a).compareTo(Version.parse(b));

/// The version a named floor in the entry describes: the version token after
/// `<label> is `. Returns null when the phrase is absent or does not name a
/// bare version, so a merged or swapped floor statement maps to nothing and
/// cannot satisfy the association check.
String? _floorVersion(String entry, String label) {
  final match = RegExp(
    r'\b' + RegExp.escape(label) + r'\s+is\s+(\d+\.\d+\.\d+)\b',
  ).firstMatch(entry);
  return match?.group(1);
}

/// Fails unless the entry names wire = [wire] and digest = [digest] by name.
/// Presence alone accepts a merged or swapped floor statement, so the
/// association is the contract.
void _expectFloors(
  String entry, {
  required String wire,
  required String digest,
}) {
  expect(
    _floorVersion(entry, 'wire floor'),
    wire,
    reason: '"wire floor" must name $wire',
  );
  expect(
    _floorVersion(entry, 'digest floor'),
    digest,
    reason: '"digest floor" must name $digest',
  );
}

void main() {
  final root = _read('CHANGELOG.md');

  test('the root changelog opens with its title', () {
    final firstLine = root
        .split('\n')
        .firstWhere((line) => line.trim().isNotEmpty);
    expect(firstLine, '# Changelog');
  });

  test('every package version has a root entry', () {
    final rootVersions = _releaseVersions(root).toSet();
    for (final package in const [
      'zorphy',
      'zorphy_annotation',
      'zorphy_migrator',
    ]) {
      final version = _versionOf(package);
      expect(
        rootVersions,
        contains(version),
        reason:
            '$package $version ships without a root CHANGELOG entry; add '
            '`## [$version]` below the title, linking the package entry',
      );
    }
  });

  test('root entries read newest first', () {
    final versions = _releaseVersions(root);
    for (var i = 1; i < versions.length; i++) {
      expect(
        _compareVersions(versions[i - 1], versions[i]),
        greaterThan(0),
        reason:
            '${versions[i - 1]} is listed above ${versions[i]}; the newest '
            'entry must be first',
      );
    }
  });

  test('the 4.0.0 root entry states the separate digest floor, not only the wire floor', () {
    // Issue #1739: a 3.8.1-generated intent does not declare
    // ZorphyIntentDigestible, so its base-typed intentDigest() throws even
    // though the wire floor is 3.8.1. The 4.0.0 root entry must keep the
    // wire floor at 3.8.1 AND state the 3.8.2 digest floor.
    final entry = _entryFor(root, '4.0.0');
    expect(entry, contains('3.8.1'), reason: 'wire floor 3.8.1 must be stated');
    expect(
      entry,
      contains('3.8.2'),
      reason: 'digest floor 3.8.2 must be stated',
    );
    expect(
      entry.toLowerCase(),
      contains('digest'),
      reason: 'the digest floor must be tied to intentDigest',
    );
    // Presence alone accepts a merged or swapped floor statement, so pin each
    // floor name to its version (review finding on #1740).
    _expectFloors(entry, wire: '3.8.1', digest: '3.8.2');
  });

  test('the floor association rejects swapped floors', () {
    final swapped = 'The wire floor is 3.8.2. The digest floor is 3.8.1.';
    expect(
      () => _expectFloors(swapped, wire: '3.8.1', digest: '3.8.2'),
      throwsA(isA<TestFailure>()),
      reason: 'a swapped floor statement must fail the association check',
    );
  });

  test('the floor association rejects a merged floor statement', () {
    final merged = 'The generated-part floors are 3.8.1 and 3.8.2.';
    expect(
      () => _expectFloors(merged, wire: '3.8.1', digest: '3.8.2'),
      throwsA(isA<TestFailure>()),
      reason: 'a merged floor statement must fail the association check',
    );
  });
}
