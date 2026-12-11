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

/// Compares two release versions by SemVer precedence: the numeric core first,
/// then a prerelease before its release (`3.0.0-dev.2` < `3.0.0`), and a
/// prerelease compared component-wise so `3.0.0-dev.9` sorts before
/// `3.0.0-dev.10`. `pub_semver` implements the precedence rules exactly;
/// `Version.parse` throws on a heading that is not a version, so
/// `## [Unreleased]` fails loudly instead of being silently misordered.
int _compareVersions(String a, String b) =>
    Version.parse(a).compareTo(Version.parse(b));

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
}
