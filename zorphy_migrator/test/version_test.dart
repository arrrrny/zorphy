import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy_migrator/src/version.dart';

/// Locates the zorphy_migrator package root by walking up from the test
/// script's directory to the nearest `pubspec.yaml`, so the assertion holds
/// whatever working directory the test runner uses.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync()) return dir;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate zorphy_migrator package root');
}

/// Reads the top-level `version:` field of a pubspec.yaml without adding a
/// yaml dependency: it is a plain column-0 key in the file's first block.
String _pubspecVersion(Directory root) {
  for (final line in File('${root.path}/pubspec.yaml').readAsLinesSync()) {
    final match = RegExp(r'^version:\s*(\S+)').firstMatch(line);
    if (match != null) return match.group(1)!;
  }
  fail('no version: field in pubspec.yaml');
}

void main() {
  group('packageVersion', () {
    test('matches the version in pubspec.yaml', () {
      // version.dart is the single source the CLI's `--version` prints and
      // the release version-sync check compares across all three packages;
      // it must not drift from the packaged version (the AGENTS.md §3.9
      // source/test pair for lib/src/version.dart).
      expect(packageVersion, _pubspecVersion(_packageRoot()));
    });

    test('is a semver string', () {
      expect(
        RegExp(r'^\d+\.\d+\.\d+([-+][0-9A-Za-z.-]+)?$')
            .hasMatch(packageVersion),
        isTrue,
        reason: 'packageVersion="$packageVersion"',
      );
    });
  });
}
