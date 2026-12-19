// Static guard for arrrrny/zorphy#1186: no bare `catch` clause may remain in
// any package's `lib/`.
//
// A bare `catch (e)` also swallows VM `Error` subclasses (`StateError`,
// `TypeError`, `AssertionError`), so a programming mistake reads as a handled
// failure. Every handler must name what it expects with `on <Type> catch`;
// a genuine boundary may name `Object` explicitly, which keeps the decision
// visible instead of implicit.
//
// The scan is structural (the analyzer's AST), not a grep: a `catch (` inside
// a comment or a string literal is not a clause, and a `CatchClause` with a
// null `exceptionType` is exactly a bare one.

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:test/test.dart';

/// The repository root, located by walking up from the current directory to
/// the first ancestor containing `zorphy/pubspec.yaml` — so the guard scans
/// from the package directory, the repository root, or any IDE-chosen cwd.
final String _repoRoot = _findRepoRoot();

String _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/zorphy/pubspec.yaml').existsSync()) {
      return dir.resolveSymbolicLinksSync();
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'could not locate the repository root: no zorphy/pubspec.yaml above '
        '${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

/// Every package whose `lib/` the guard owns.
const _packages = ['zorphy', 'zorphy_annotation', 'zorphy_migrator'];

class _BareCatchCollector extends RecursiveAstVisitor<void> {
  final List<CatchClause> bare = [];

  @override
  void visitCatchClause(CatchClause node) {
    if (node.exceptionType == null) bare.add(node);
    super.visitCatchClause(node);
  }
}

void main() {
  test('no bare catch clause remains in any package lib/', () {
    final violations = <String>[];
    var filesScanned = 0;

    for (final package in _packages) {
      final libDir = Directory('$_repoRoot/$package/lib');
      expect(
        libDir.existsSync(),
        isTrue,
        reason: '$package/lib must exist under $_repoRoot',
      );

      final files =
          libDir
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));

      for (final file in files) {
        filesScanned++;
        final parsed = parseString(content: file.readAsStringSync());
        final collector = _BareCatchCollector();
        parsed.unit.accept(collector);
        for (final clause in collector.bare) {
          final location = parsed.lineInfo.getLocation(clause.offset);
          violations.add(
            '${file.path.replaceFirst('$_repoRoot/', '')}:'
            '${location.lineNumber}',
          );
        }
      }
    }

    // A guard that scanned nothing would pass vacuously.
    expect(filesScanned, greaterThan(0));
    expect(
      violations,
      isEmpty,
      reason:
          'bare `catch (...)` clauses found (name the expected type with '
          '`on <Type> catch`, or `on Object catch` at a real boundary):\n'
          '  ${violations.join('\n  ')}',
    );
  });
}
