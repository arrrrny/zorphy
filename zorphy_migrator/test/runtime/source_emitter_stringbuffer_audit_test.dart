// StringBuffer emission audit for the migrator's Dart-source renderers
// (arrrrny/zorphy#368).
//
// The v3 constitution (AGENTS.md §3.1) is "100% package:code_builder
// Emission — ZERO StringBuffer". `ZorphyRenderer` in
// `lib/src/mapping.dart` used to assemble migrated Dart declarations through a
// StringBuffer; it now builds code_builder specs and formats once.
//
// This is a NARROW audit: it rejects `StringBuffer` in the Dart-source
// renderer (`lib/src/mapping.dart` — derived by role, not a repository-wide
// ban), not a ban on non-source string assembly. The rewriter's unified-diff
// builder, the report formatter and the CLI output all legitimately use it,
// and §3.1 permits that.

import 'dart:io';

import 'package:test/test.dart';

/// The package root: the nearest ancestor of the current working directory (or
/// the test script's directory) that holds a `pubspec.yaml`.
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
  fail(
    'could not locate zorphy_migrator package root from ${Directory.current}',
  );
}

void main() {
  group('the migrator renderer carries no StringBuffer (#368)', () {
    // Matches a real `StringBuffer` use, not a doc comment that merely names
    // it in prose (the renderer references the rule in its class doc).
    final bufferRe = RegExp(r'\bStringBuffer\b');
    final root = _packageRoot();

    // The renderer is the only `lib/src/` file that assembles Dart
    // declarations; `rewriter.dart` (unified diff), `report.dart` and
    // `cli.dart` (terminal output) are §3.1-permitted uses and are
    // deliberately NOT in this set. The set is derived by role so a new
    // renderer is gated the day it lands.
    final targets = _rendererFilesIn('${root.path}/lib/src');

    test('the derived renderer set is non-empty and every path exists', () {
      expect(targets, isNotEmpty);
      final missing = targets.where((f) => !f.existsSync()).toList();
      expect(
        missing.map((f) => f.path),
        isEmpty,
        reason: 'derived renderer paths that no longer exist',
      );
    });

    for (final file in targets) {
      final name = file.path.substring(root.path.length + 1);
      test('$name builds source without StringBuffer', () {
        _expectNoStringBuffer(file, bufferRe);
      });
    }
  });
}

/// The migrator's Dart-source renderers under [dir]: any `.dart` file whose
/// name ends in `_renderer.dart`, plus `mapping.dart` (which holds
/// `ZorphyRenderer`). Sorted for a stable test order.
List<File> _rendererFilesIn(String dir) {
  final directory = Directory(dir);
  if (!directory.existsSync()) return const [];
  return directory
      .listSync()
      .whereType<File>()
      .where(
        (f) =>
            f.path.endsWith('.dart') &&
            (f.uri.pathSegments.last.endsWith('_renderer.dart') ||
                f.uri.pathSegments.last == 'mapping.dart'),
      )
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

void _expectNoStringBuffer(File file, RegExp bufferRe) {
  final src = _stripComments(file.readAsStringSync());
  final offenders = bufferRe
      .allMatches(src)
      .map((m) => src.substring(0, m.start).split('\n').length)
      .toList();
  expect(
    offenders,
    isEmpty,
    reason:
        '${file.path} assembles Dart source with StringBuffer (lines '
        '${offenders.join(', ')}); the v3 rule is 100% package:code_builder '
        'emission — build the declarations as specs and format once (#368)',
  );
}

/// Removes `//` line comments and `/* … */` block comments so the audit does
/// not trip on a doc comment that merely NAMES `StringBuffer` in prose.
String _stripComments(String src) {
  final out = StringBuffer();
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    if (c == '/' && i + 1 < src.length && src[i + 1] == '/') {
      while (i < src.length && src[i] != '\n') {
        i++;
      }
    } else if (c == '/' && i + 1 < src.length && src[i + 1] == '*') {
      i += 2;
      while (i + 1 < src.length && !(src[i] == '*' && src[i + 1] == '/')) {
        i++;
      }
      i += 2;
    } else {
      out.write(c);
      i++;
    }
  }
  return out.toString();
}
