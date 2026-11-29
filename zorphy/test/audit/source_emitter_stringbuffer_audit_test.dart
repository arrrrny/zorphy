// StringBuffer emission audit for the remaining Dart-source emitters
// (arrrrny/zorphy#368).
//
// The v3 constitution (AGENTS.md §3.1) is "100% package:code_builder
// Emission — ZERO StringBuffer". This audit covers every CLI/MCP Dart-source
// emitter: the archetype template
// (`lib/src/cli/generators/entity_template_generator.dart`), the enum/index/
// field-insertion orchestrator (`lib/src/cli/entity_creator.dart`), and the MCP
// handlers (`lib/src/mcp/zorphy_mcp_server.dart`). MCP handlers delegate source
// creation to those code_builder-backed helpers and must not regress to
// hand-assembled Dart source. Report-formatting buffers elsewhere in the CLI are
// intentionally out of scope.
//
// It also covers the migrator's renderer
// (`zorphy_migrator/lib/src/mapping.dart`), which lives in the sibling
// `zorphy_migrator` package; this test reaches it by a bounded relative path
// from the package root, and SKIPS that half (loudly) when the sibling
// checkout is absent — the migrator package carries the same audit for its own
// file, so the invariant is still gated where it runs.

import 'dart:io';

import 'package:test/test.dart';

/// The package root: the nearest ancestor of the current working directory (or
/// the test script's directory) that holds a `pubspec.yaml`. `dart test` runs
/// from the package root, but `Platform.script` under the runner does not
/// point at this file, so the root is discovered by walking up.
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
  fail('could not locate zorphy package root from ${Directory.current}');
}

void main() {
  group('Dart-source emitters carry no StringBuffer (#368, #385)', () {
    final bufferRe = RegExp(r'\bStringBuffer\b');
    final root = _packageRoot();
    final emitters = <String, String>{
      'entity_template_generator.dart':
          '${root.path}/lib/src/cli/generators/entity_template_generator.dart',
      'entity_creator.dart': '${root.path}/lib/src/cli/entity_creator.dart',
      'zorphy_mcp_server.dart':
          '${root.path}/lib/src/mcp/zorphy_mcp_server.dart',
    };

    for (final entry in emitters.entries) {
      test('${entry.key} builds source without StringBuffer', () {
        final file = File(entry.value);
        expect(
          file.existsSync(),
          isTrue,
          reason: 'expected the Dart-source emitter at ${file.path}',
        );
        _expectNoStringBuffer(file, bufferRe);
      });
    }

    test('entity_creator.dart builds source without StringBuffer', () {
      final root = _packageRoot();
      final file = File('${root.path}/lib/src/cli/entity_creator.dart');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'expected the CLI emission orchestrator at ${file.path}',
      );
      _expectNoStringBuffer(file, bufferRe);
    });

    test('zorphy_migrator mapping.dart builds source without StringBuffer', () {
      final file = File('${root.path}/../zorphy_migrator/lib/src/mapping.dart');
      if (!file.existsSync()) {
        markTestSkipped(
          'sibling zorphy_migrator checkout not present; its own package '
          'audit gates this file where it runs',
        );
        return;
      }
      _expectNoStringBuffer(file, bufferRe);
    });
  });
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
/// not trip on a doc comment that merely NAMES `StringBuffer` in prose (both
/// emitters reference the rule in their class docs). String literals are left
/// intact — a `StringBuffer` inside a string is not an emission path, but no
/// emitter carries one, and a real use is always in code position.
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
