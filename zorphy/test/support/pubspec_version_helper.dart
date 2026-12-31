// Test helper: reads the `zorphy` package's own metadata from
// `zorphy/pubspec.yaml` at test time instead of from hardcoded literals that
// drift on every release bump.
//
// Fail-closed: throws [StateError] if the package pubspec cannot be located
// or lacks the requested field, never silently falling back to a stale
// literal.
//
// `pubspecVersion` is the issue's reader (`version:`). `sdkConstraint`
// exposes the package's `environment.sdk` so the golden probe package's
// hardcoded SDK constraint is driven from the same source of truth.
import 'dart:io';

/// The `zorphy` package version, read from `zorphy/pubspec.yaml`.
String get pubspecVersion => _topLevelVersion();

/// The `zorphy` package SDK constraint (`environment.sdk`), read from
/// `zorphy/pubspec.yaml`.
String get sdkConstraint => _pubspecSdkConstraint();

String _topLevelVersion() {
  final yaml = _packagePubspec();
  // Raw string: `\s` and the `$` end-anchor are regex syntax, not Dart
  // interpolation. Anchored at column 0 so only the top-level `version:`
  // matches, not a dependency's sub-key.
  final match = RegExp(
    r'^version:\s*(\S+)\s*$',
    multiLine: true,
  ).firstMatch(yaml);
  if (match == null) {
    throw StateError(
      'pubspec_version_helper: no top-level `version:` in the zorphy pubspec '
      '(${_packagePath()})',
    );
  }
  return match.group(1)!;
}

String _pubspecSdkConstraint() {
  final yaml = _packagePubspec();
  // The pubspec nests the SDK constraint under `environment:`:
  //   environment:
  //     sdk: ">=3.13.0 <4.0.0"
  final match = RegExp(
    r'^\s*sdk:\s*"?([^"\n]+?)"?\s*$',
    multiLine: true,
  ).firstMatch(yaml);
  if (match == null) {
    throw StateError(
      'pubspec_version_helper: no `environment.sdk` in the zorphy pubspec '
      '(${_packagePath()})',
    );
  }
  return match.group(1)!;
}

String _packagePubspec() => File(_packagePath()).readAsStringSync();

/// Walks up from the script location and the working directory to the
/// `zorphy` package pubspec (the one declaring `name: zorphy`) and returns
/// its path. The monorepo root is `zorphy_monorepo`, so the first
/// `name: zorphy` pubspec upward is the package itself.
String _packagePath() {
  final starts = <Directory>[
    Directory(Platform.script.path).parent,
    Directory.current,
  ];
  for (final start in starts) {
    var dir = start;
    while (true) {
      final candidate = File('${dir.path}/pubspec.yaml');
      if (candidate.existsSync()) {
        final text = candidate.readAsStringSync();
        if (RegExp(r'^name:\s*zorphy\s*$', multiLine: true).hasMatch(text)) {
          return candidate.path;
        }
      }
      if (dir.path == '/') break;
      dir = Directory(dir.parent.path);
    }
  }
  throw StateError(
    'pubspec_version_helper: could not locate the zorphy pubspec.yaml '
    'above ${Directory.current.path} or ${Platform.script.path}',
  );
}
