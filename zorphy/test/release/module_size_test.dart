/// The <= 600 LOC module ceiling for the monoliths of #1026 and #1116 (issue #1463 acceptance: split the 3 files > 600).
///
/// Each issue decomposes > 600-LOC sources along AST-stage boundaries and
/// names the ceiling per resulting source file. A ceiling nobody checks is a
/// suggestion: this test reads the tree and fails the moment one of those
/// modules grows back into a monolith.
library;

import 'dart:io';

import 'package:test/test.dart';

/// Repo-relative root the test resolves paths against.
const String repoRoot = '..';

/// The largest module any of the nine may leave behind.
const int moduleCeiling = 600;

/// The three packages' hand-written `lib/` trees. `zorphy_annotation/lib/src/`
/// holds unrelated modules, so its files are scanned too (the issue is
/// repo-wide; the nine-monolith list is only a subset).
const List<String> libRoots = <String>[
  'zorphy/lib',
  'zorphy_annotation/lib',
  'zorphy_migrator/lib',
];

/// Exempt: generated parts, fixtures, export-only barrels, and anything under
/// an `example/` or `tool/` tree (not hand-written library sources).
bool isExempt(String path) {
  if (path.contains('/example/') || path.contains('/tool/')) return true;
  if (RegExp(r'\.(g\.dart|zorphy\.dart|freezed\.dart|zorphy2\.dart)$')
      .hasMatch(path)) {
    return true;
  }
  if (path.contains('/fixtures/') || path.contains('/fixtures')) return true;
  return false;
}

/// Every hand-written `lib/**/*.dart` file under the three packages — the
/// full scan the hardcoded nine-monolith list missed (issue #1463 finding 3:
/// 16 `lib/` files were > 350 LOC, including 3 > 600). Export-only barrels
/// are exempt (no behavior to cap).
List<String> allModules() {
  final modules = <String>[];
  for (final root in libRoots) {
    final dir = Directory('$repoRoot/$root');
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final path = entity.path.replaceAll(r'\', '/');
      final rel = path.startsWith('$repoRoot/')
          ? path.substring('$repoRoot/'.length)
          : path;
      if (!rel.endsWith('.dart')) continue;
      if (isExempt(rel)) continue;
      // Export-only barrel: every code directive is `export`/`library`.
      if (_isBarrel(rel)) continue;
      modules.add(rel);
    }
  }
  return modules..sort();
}

/// True when the file's code directives are all `export`/`library` (a barrel).
bool _isBarrel(String relativePath) {
  final source = File('$repoRoot/$relativePath').readAsStringSync();
  final stripped = source
      .split(RegExp(r'//[^\n]*|/\*.*?\*/', multiLine: true))
      .join('\n');
  final directives = stripped
      .split(RegExp(r';\s*'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
  if (directives.isEmpty) return false;
  return directives.every(
    (d) =>
        d.startsWith('export ') ||
        RegExp(r'^library\b').hasMatch(d) ||
        RegExp(r'^part of\b').hasMatch(d),
  );
}

void main() {
  test(
    'every hand-written lib module is <= $moduleCeiling LOC (full scan)',
    () {
      final oversized = <String>[];
      for (final path in allModules()) {
        final lines = File('$repoRoot/$path').readAsLinesSync().length;
        if (lines > moduleCeiling) oversized.add('$path: $lines');
      }
      expect(
        oversized,
        isEmpty,
        reason:
            '#1463 generalizes #1026: every hand-written lib/**/*.dart in the '
            'three packages is <= $moduleCeiling LOC; these grew back:\n'
            '${oversized.join('\n')}',
      );
    },
  );
}
