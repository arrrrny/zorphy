// StringBuffer emission audit for the migrator's Dart-source renderer
// (arrrrny/zorphy#368).
//
// The v3 constitution (AGENTS.md §3.1) is "100% package:code_builder
// Emission — ZERO StringBuffer". `ZorphyRenderer` in
// `lib/src/mapping.dart` used to assemble migrated Dart declarations through a
// StringBuffer; it now builds code_builder specs and formats once.
//
// This is a NARROW audit: it rejects `StringBuffer` in exactly this one
// Dart-source emitter file, not a repository-wide ban on non-source string
// assembly (the rewriter's unified-diff builder legitimately uses it).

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

    test('mapping.dart builds source without StringBuffer', () {
      final root = _packageRoot();
      final file = File('${root.path}/lib/src/mapping.dart');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'expected the migrator renderer at ${file.path}',
      );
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
    });
  });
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
