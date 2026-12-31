// StringBuffer emission audit for the remaining Dart-source emitters
// (arrrrny/zorphy#368).
//
// The v3 constitution (AGENTS.md §3.1) is "100% package:code_builder
// Emission — ZERO StringBuffer". This audit covers every Dart-source emitter:
// the whole `lib/src/emission/` directory and the contract-test emitter
// (`lib/src/contract_test/`, both derived from the tree, so a new emitter is
// gated the day it lands), plus the CLI/MCP
// emitters that live outside them — the archetype template
// (`lib/src/cli/generators/entity_template_generator.dart`), the
// enum/index/field-insertion orchestrator (`lib/src/cli/entity_creator.dart`),
// and the MCP handlers (`lib/src/mcp/zorphy_mcp_server.dart`). MCP handlers
// delegate source creation to those code_builder-backed helpers and must not
// regress to hand-assembled Dart source. Report-formatting buffers elsewhere in
// the CLI are intentionally out of scope, as §3.1 permits them.
//
// It also covers the migrator's renderer
// (`zorphy_migrator/lib/src/mapping.dart`), which lives in the sibling
// `zorphy_migrator` package; this test discovers it by walking up from the
// package root and FAILS when it is not resolvable — a missing sibling is a
// broken workspace invariant, not a silent skip (the migrator package carries
// the same audit for its own file, so the invariant is still gated where it
// runs).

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

    // The target set is DERIVED from the tree, not enumerated. A hardcoded
    // list silently stops covering a new emitter the day it is added — the
    // rule then protects only the files someone remembered to name. Every
    // Dart file under the emission directories is gated automatically, and
    // the named CLI/MCP emitters stay covered explicitly because they live
    // outside those directories.
    final targets = <String, File>{
      for (final dir in const [
        'lib/src/emission',
        'lib/src/contract_test',
        // The extracted part directories stay in scope with their facades: a
        // handler that moved out of `zorphy_mcp_server.dart` or
        // `entity_creator.dart` must not fall out of this audit.
        'lib/src/cli/entity_creator',
        'lib/src/mcp/zorphy_mcp_server',
      ])
        for (final file in _dartFilesIn('${root.path}/$dir')) file.path: file,
      for (final path in const [
        'lib/src/cli/generators/entity_template_generator.dart',
        'lib/src/cli/entity_creator.dart',
        'lib/src/mcp/zorphy_mcp_server.dart',
      ])
        '${root.path}/$path': File('${root.path}/$path'),
    };

    test('the derived emitter set is non-empty and every path exists', () {
      // Guards the guard: a rename or a moved directory must fail loudly
      // here rather than silently shrink coverage to zero. `_dartFilesIn`
      // returns an empty list for a missing directory, and the named CLI/MCP
      // emitters above are always present, so without the explicit source-dir
      // existence check a renamed/moved `lib/src/emission`
      // would leave `targets` non-empty and every path resolvable — the guard
      // would pass while coverage silently collapsed to the 3 named emitters.
      // That is the exact anti-drift failure this audit exists to prevent
      // (#425 review).
      const srcDirs = [
        'lib/src/emission',
        'lib/src/contract_test',
        'lib/src/cli/entity_creator',
        'lib/src/mcp/zorphy_mcp_server',
      ];
      for (final dir in srcDirs) {
        expect(
          Directory('${root.path}/$dir').existsSync(),
          isTrue,
          reason: 'emitter source dir moved or renamed: $dir',
        );
      }
      expect(targets, isNotEmpty);
      final missing = targets.values.where((f) => !f.existsSync()).toList();
      expect(
        missing.map((f) => f.path),
        isEmpty,
        reason: 'derived emitter paths that no longer exist',
      );
    });

    for (final file in targets.values) {
      final name = file.path.substring(root.path.length + 1);
      test('$name builds source without StringBuffer', () {
        _expectNoStringBuffer(file, bufferRe);
      });
    }

    test('zorphy_migrator mapping.dart builds source without StringBuffer', () {
      // #1597: the migrator is a workspace sibling, so discover it instead of
      // hardcoding a relative path and skipping when it is absent — a silent
      // skip is the anti-mask defect. In this workspace the sibling is always
      // present; one that cannot resolve it is a broken precondition and must
      // fail loudly, not skip.
      final migratorTargets = _discoverMigratorTargets(root);
      expect(
        migratorTargets,
        isNotEmpty,
        reason:
            'zorphy_migrator/lib/src/mapping.dart not discovered from the '
            'zorphy package root ${root.path}; the migrator half of this audit '
            'is a workspace invariant and cannot silently skip',
      );
      for (final path in migratorTargets) {
        _expectNoStringBuffer(File(path), bufferRe);
      }
    });
  });
}

/// Every `.dart` file under [dir], recursing into subdirectories so a future
/// emitter added in a nested folder is gated the day it lands (the tree is
/// flat today, but a non-recursive listing would silently miss a subdirectory
/// emitter — #425 review), sorted by path for a stable test order.
List<File> _dartFilesIn(String dir) {
  final directory = Directory(dir);
  if (!directory.existsSync()) return const [];
  return directory
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

/// The `mapping.dart` of the `zorphy_migrator` workspace package, discovered by
/// walking up from [root] for a sibling `zorphy_migrator/lib/src/mapping.dart`.
/// Empty when the workspace has no migrator — the caller asserts that is never
/// the case (#1597: no silent skip).
List<String> _discoverMigratorTargets(Directory root) {
  var dir = root;
  while (true) {
    final candidate = File('${dir.path}/zorphy_migrator/lib/src/mapping.dart');
    if (candidate.existsSync()) return <String>[candidate.path];
    final parent = dir.parent;
    if (parent.path == dir.path) return const <String>[];
    dir = parent;
  }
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
