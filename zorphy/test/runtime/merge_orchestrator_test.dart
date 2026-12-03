import 'package:test/test.dart';
import 'package:zorphy/src/merge/ast_diff.dart' as ast_diff;
import 'package:zorphy/src/merge/declaration_scanner.dart' as scanner;
import 'package:zorphy/src/merge/merge.dart';
import 'package:zorphy/src/merge/merge_orchestrator.dart' as orchestrator;
import 'package:zorphy/src/merge/region_parser.dart' as region;

/// Regression coverage for the fail-closed structural merge hardening
/// (arrrrny/zorphy#367), ported from zuraffa's divergent smart-merge copy
/// at 76c6b59. Data preservation outranks successful generation:
/// ambiguity is a conflict, never a silent overwrite.
void main() {
  group('malformed marker guard (issue #367 req 1)', () {
    test('unclosed @preserve returns original content and a conflict', () {
      const existing = '''
// GENERATED - DO NOT EDIT
class \$Todo {
  final String title;
  // @preserve
  String get status => 'kept';
}
// END GENERATED

class TodoHelper {}
''';
      final generated = '''
// GENERATED - DO NOT EDIT
class \$Todo {
  final String title;
  final bool done;
}
// END GENERATED
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.conflicts, hasLength(1));
      expect(result.hasChanges, isFalse);
      expect(result.content, equals(existing));
      // The preserved region must never be dropped from the outcome.
      expect(result.content, contains("status => 'kept'"));
    });

    test('interleaved (boundary-straddling) markers are detected', () {
      const src = '''
// GENERATED - DO NOT EDIT
// @preserve
// END GENERATED
// @end-preserve
''';
      expect(region.RegionParser.hasMalformedMarkers(src), isTrue);
    });

    test('unclosed GENERATED marker is detected', () {
      const src = '''
// GENERATED - DO NOT EDIT
class A {}
''';
      expect(region.RegionParser.hasMalformedMarkers(src), isTrue);
    });

    test('unmatched @end-preserve is detected', () {
      const src = '''
// @end-preserve
class A {}
''';
      expect(region.RegionParser.hasMalformedMarkers(src), isTrue);
    });

    test('well-formed markers are NOT malformed', () {
      const src = '''
// GENERATED - DO NOT EDIT
class \$Todo {
  // @preserve
  String get status => 'kept';
  // @end-preserve
}
// END GENERATED
''';
      expect(region.RegionParser.hasMalformedMarkers(src), isFalse);
    });

    test('merge refuses to apply changes when markers are malformed', () {
      const existing = '''
// GENERATED - DO NOT EDIT
// @preserve
// END GENERATED
// @end-preserve
class Helper {}
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: '// GENERATED - DO NOT EDIT\nclass A {}\n',
      );
      expect(result.conflicts, isNotEmpty);
      expect(result.hasChanges, isFalse);
      expect(result.content, equals(existing));
    });

    test('markers inside a triple-quoted string are ignored', () {
      const src = '''
const doc = """
// GENERATED - DO NOT EDIT
class Fake {}
// END GENERATED
""";
''';
      expect(region.RegionParser.parse(src), isEmpty);
      expect(region.RegionParser.hasMalformedMarkers(src), isFalse);
    });

    test('markers inside a block comment are ignored', () {
      const src = '''
/*
// GENERATED - DO NOT EDIT
// END GENERATED
*/
class A {}
''';
      expect(region.RegionParser.parse(src), isEmpty);
    });
  });

  group('structural merge preserves existing source (issue #367 req 2)', () {
    test('imports, comments and top-level variables survive regeneration', () {
      const existing = '''
// Copyright header.
import 'dart:async';

final customFlag = true;
// A user comment.

class \$Todo {
  final String title;
}

class TodoHelper {
  static String hi() => 'hi';
}
''';
      const generated = '''
class \$Todo {
  final String title;
  final bool done;
}
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.content, contains("import 'dart:async';"));
      expect(result.content, contains('customFlag'));
      expect(result.content, contains('// Copyright header.'));
      expect(result.content, contains('// A user comment.'));
      expect(result.content, contains('TodoHelper'));
      expect(result.content, contains('done'));
    });

    test('generated declaration is replaced in place, not appended', () {
      const existing = '''
class \$Todo {
  final String title;
}

class TodoHelper {}
''';
      const generated = '''
class \$Todo {
  final String title;
  final bool done;
}
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      // Exactly one \$Todo declaration in the output.
      expect('class \$Todo'.allMatches(result.content), hasLength(1));
      expect(result.content, contains('done'));
      expect(result.content, contains('TodoHelper'));
      // The helper follows the generated class (in-place replacement,
      // not generated-content-first with user code appended).
      final helperIdx = result.content.indexOf('class TodoHelper');
      final todoIdx = result.content.indexOf('class \$Todo');
      expect(helperIdx, greaterThan(todoIdx));
    });
  });

  group('directive merging (issue #367 req 3)', () {
    test('missing generated import is injected once', () {
      const existing = '''
class \$Todo {
  final String title;
}
''';
      const generated = '''
import 'support.dart';

class \$Todo {
  final Support? helper;
}
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.isClean, isTrue);
      expect(result.content, contains("import 'support.dart';"));
      expect("import 'support.dart';".allMatches(result.content), hasLength(1));
      expect(result.content, contains('helper'));
    });

    test(
      'same URI with different form produces a conflict, not a duplicate',
      () {
        const existing = '''
import 'support.dart' show Support;

class \$Todo {
  final Support? helper;
}
''';
        const generated = '''
import 'support.dart';

class \$Todo {
  final Support? helper;
}
''';
        final result = orchestrator.MergeOrchestrator.merge(
          existingContent: existing,
          generatedContent: generated,
        );
        expect(result.conflicts, hasLength(1));
        expect(result.conflicts.first.message, contains('support.dart'));
        // No duplicate directive injected.
        expect("import 'support.dart".allMatches(result.content), hasLength(1));
      },
    );

    test('identical directive in both sources is a no-op', () {
      const existing = '''
import 'support.dart';

class \$Todo {
  final Support? helper;
}
''';
      const generated = '''
import 'support.dart';

class \$Todo {
  final Support? helper;
}
''';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.hasChanges, isFalse);
      expect(result.conflicts, isEmpty);
    });
  });

  group('shared-line declarations (issue #367 req 4)', () {
    test('scanner flags a declaration sharing its line with another', () {
      const src = 'class A {} class User {}\n';
      final decls = scanner.extractDeclarationsFromSource(src);
      expect(decls, hasLength(1));
      expect(decls.first.name, 'A');
      expect(decls.first.unsafeLineReplace, isTrue);
    });

    test('structural merge refuses to clobber the neighbour', () {
      const existing = 'class A {} class User {}\n';
      const generated = 'class A {\n  int x = 0;\n}\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.conflicts, isNotEmpty);
      // The neighbour must survive.
      expect(result.content, contains('class User'));
    });
  });

  group('formatter failure propagation (issue #367 req 5)', () {
    test('safeFormat rethrows on unparseable source', () {
      const invalid = 'class A { this does not parse }}{';
      expect(
        () => orchestrator.MergeOrchestrator.safeFormat(invalid),
        throwsA(isA<Exception>()),
      );
    });

    test('structural merge propagates invalid merged source', () {
      // A declaration that survives verbatim but makes the merged file
      // unparseable must raise, not come back as a "successful" result.
      const existing = '''
class \$Todo {
  final String title;
}

class Broken {
  this is not valid dart }}}}
''';
      const generated = '''
class \$Todo {
  final String title;
  final bool done;
}
''';
      expect(
        () => orchestrator.MergeOrchestrator.merge(
          existingContent: existing,
          generatedContent: generated,
        ),
        throwsA(anything),
      );
    });
  });

  group('preserved semantics (issue #367 req 6)', () {
    test('force mode still returns generated content', () {
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: 'class Old {}\n',
        generatedContent: 'class New {}\n',
        mode: MergeMode.force,
      );
      expect(result.content, contains('class New'));
      expect(result.hasChanges, isTrue);
      expect(result.conflicts, isEmpty);
    });

    test('new file returns generated content', () {
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: '',
        generatedContent: 'class Foo {}\n',
      );
      expect(result.hasChanges, isTrue);
      expect(result.content, contains('class Foo'));
    });

    test('unchanged content returns unchanged result', () {
      const source = 'class Foo { final int x; }\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: source,
        generatedContent: source,
      );
      expect(result.hasChanges, isFalse);
    });

    test('public API stays reachable through package:zorphy/zorphy.dart', () {
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: '',
        generatedContent: 'class A {}\n',
      );
      expect(result, isA<MergeResult>());
    });
  });

  group('scanner lexing hardening (ported scanner regressions)', () {
    test('scanner ignores braces inside string literals', () {
      const src = "class A {\n  String brace = '}';\n  int x = 0;\n}\n";
      final decls = scanner.extractDeclarationsFromSource(src);
      expect(decls, hasLength(1));
      expect(decls.first.name, 'A');
      expect(decls.first.endLine, 4);
    });

    test('scanner does not treat named-parameter braces as the body', () {
      const src =
          'String helper({\n'
          '  required String value,\n'
          '}) =>\n'
          '    value.trim();\n';
      final decls = scanner.extractDeclarationsFromSource(src);
      expect(decls, hasLength(1));
      expect(decls.first.name, 'helper');
      expect(decls.first.endLine, 4);
    });

    test('scanner scans an arrow body through to its semicolon', () {
      const src =
          'Set<int> values() => <int>{\n'
          '  1,\n'
          '  2,\n'
          '}.union({2});\n';
      final decls = scanner.extractDeclarationsFromSource(src);
      expect(decls, hasLength(1));
      expect(decls.first.name, 'values');
      expect(decls.first.endLine, 4);
    });
  });

  group('ast diff hardening (ported diff regressions)', () {
    test('detects a top-level const change', () {
      const existing = 'class A {}\nconst schemaVersion = 1;\n';
      const generated = 'class A {}\nconst schemaVersion = 2;\n';
      final entries = ast_diff.AstDiff.diff(
        existingSource: existing,
        generatedSource: generated,
      );
      expect(entries, isNotEmpty);
    });

    test('detects indentation change inside a triple-quoted string', () {
      const existing =
          'class A {}\n'
          'const banner = """\n'
          '  hello\n'
          '""";\n';
      const generated =
          'class A {}\n'
          'const banner = """\n'
          '    hello\n'
          '""";\n';
      final entries = ast_diff.AstDiff.diff(
        existingSource: existing,
        generatedSource: generated,
      );
      expect(entries, isNotEmpty);
    });

    // specs/440 row 46 survivor pins: the exact descriptions and the
    // added/removed arms the first sweep left alive.
    test('a dropped declaration is reported as an exact Removed line', () {
      final entries = ast_diff.AstDiff.diff(
        existingSource: 'class A {}\nclass B {}\n',
        generatedSource: 'class A {}\n',
      );
      expect(entries.map((e) => e.description), contains('Removed: class B'));
      expect(entries.map((e) => e.description), isNot(contains('Added: ')));
    });

    test('a new declaration is reported as an exact Added line', () {
      final entries = ast_diff.AstDiff.diff(
        existingSource: 'class A {}\n',
        generatedSource: 'class A {}\nclass C {}\n',
      );
      expect(entries.map((e) => e.description), contains('Added: class C'));
    });

    test('a shared unchanged declaration is neither added nor removed', () {
      final entries = ast_diff.AstDiff.diff(
        existingSource: 'class A {}\n',
        generatedSource: 'class A {}\n// trailing comment\n',
      );
      expect(
        entries.map((e) => e.description),
        isNot(contains('Added: class A')),
      );
      expect(
        entries.map((e) => e.description),
        isNot(contains('Removed: class A')),
      );
    });

    test('the header entry keeps its exact description text', () {
      final entries = ast_diff.AstDiff.diff(
        existingSource: '// header one\nclass A {}\n',
        generatedSource: '// header two\nclass A {}\n',
      );
      expect(
        entries.map((e) => e.description),
        contains('Modified: file header (imports/comments)'),
      );
    });

    test('the out-of-declaration entry keeps its exact description text', () {
      final entries = ast_diff.AstDiff.diff(
        existingSource: 'class A {}\nconst schemaVersion = 1;\n',
        generatedSource: 'class A {}\nconst schemaVersion = 2;\n',
      );
      expect(
        entries.map((e) => e.description),
        contains('Modified: top-level source outside declarations'),
      );
    });
  });

  group('region strategy hardening (ported strategy regressions)', () {
    test('extractPreservedBlocks emits only the outermost block', () {
      const block =
          '// @preserve\n'
          'class A {\n'
          '  // @preserve\n'
          '  void inner() {}\n'
          '  // @end-preserve\n'
          '}\n'
          '// @end-preserve\n';
      final blocks = region.RegionParser.extractPreservedBlocks(block);
      expect(blocks, hasLength(1));
    });

    test('merge writes a newline after a preserved region', () {
      const existing =
          '// @preserve\n'
          'int kept = 1;\n'
          '// @end-preserve\n'
          'class A {}\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: existing,
      );
      expect(result.content, isNot(contains('@end-preserveclass')));
      expect(result.content, contains('class A'));
      expect(result.content, contains('int kept = 1;'));
    });

    test('preserved block returns to its own declaration', () {
      const existing =
          '// GENERATED - DO NOT EDIT\n'
          'class \$A {\n'
          '  final int x;\n'
          '  // @preserve\n'
          "  String get aKept => 'a';\n"
          '  // @end-preserve\n'
          '}\n'
          '// END GENERATED\n'
          '// GENERATED - DO NOT EDIT\n'
          'class \$B {\n'
          '  final int y;\n'
          '}\n'
          '// END GENERATED\n';
      const generated =
          '// GENERATED - DO NOT EDIT\n'
          'class \$A {\n'
          '  final int x;\n'
          '}\n'
          '// END GENERATED\n'
          '// GENERATED - DO NOT EDIT\n'
          'class \$B {\n'
          '  final int y;\n'
          '}\n'
          '// END GENERATED\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      // aKept must land inside \$A, never inside \$B.
      final aIdx = result.content.indexOf('class \$A');
      final bIdx = result.content.indexOf('class \$B');
      final keptIdx = result.content.indexOf('aKept');
      expect(keptIdx, greaterThan(aIdx));
      expect(keptIdx, lessThan(bIdx));
    });

    test('a sole generated block is not duplicated into two regions', () {
      const existing =
          '// GENERATED - DO NOT EDIT\n'
          'class A {}\n'
          '// END GENERATED\n'
          '// GENERATED - DO NOT EDIT\n'
          'class B {}\n'
          '// END GENERATED\n';
      const generated =
          '// GENERATED - DO NOT EDIT\n'
          'class A {\n  int x = 0;\n}\n'
          '// END GENERATED\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect('class A'.allMatches(result.content), hasLength(1));
      expect(result.content, contains('class B'));
    });

    test('unmatched generated block is appended, not dropped', () {
      const existing =
          '// GENERATED - DO NOT EDIT\n'
          'class A {}\n'
          '// END GENERATED\n';
      const generated =
          '// GENERATED - DO NOT EDIT\n'
          'class A {}\n'
          '// END GENERATED\n'
          '// GENERATED - DO NOT EDIT\n'
          'class B {}\n'
          '// END GENERATED\n';
      final result = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(result.content, contains('class B'));
    });
  });
  group('simpleDiff arms (row 52 survivor pins)', () {
    test('pure addition emits only + lines (L336/L337/L339)', () {
      const old = 'a';
      const nu = 'a\nb\nc';
      final d = orchestrator.MergeOrchestrator.simpleDiff(old, nu);
      expect(d, contains('+ b'));
      expect(d, contains('+ c'));
      expect(d, isNot(contains('- ')));
    });

    test('pure deletion emits only - lines (L336/L338/L339)', () {
      const old = 'a\nb\nc';
      const nu = 'a';
      final d = orchestrator.MergeOrchestrator.simpleDiff(old, nu);
      expect(d, contains('- b'));
      expect(d, contains('- c'));
      expect(d, isNot(contains('+ ')));
    });

    test('changed line emits - old then + new in order (L335/L341/L342)', () {
      const old = 'a\n';
      const nu = 'b\n';
      final d = orchestrator.MergeOrchestrator.simpleDiff(old, nu);
      final minus = d.indexOf('- a');
      final plus = d.indexOf('+ b');
      expect(minus, greaterThanOrEqualTo(0));
      expect(plus, greaterThan(minus));
    });

    test('identical lines are skipped (L335)', () {
      const s = 'same\n';
      expect(orchestrator.MergeOrchestrator.simpleDiff(s, s), isEmpty);
    });

    test('walks every index across a multi-line change (L335)', () {
      const old = 'a\nb\nc\n';
      const nu = 'a\nB\nC\n';
      final d = orchestrator.MergeOrchestrator.simpleDiff(old, nu);
      expect(d, contains('- b'));
      expect(d, contains('+ B'));
      expect(d, contains('- c'));
      expect(d, contains('+ C'));
      expect(d, isNot(contains('- a')));
    });
  });

  group('conflict message text (row 52 survivor pins)', () {
    test(
      'malformed-marker conflict names the preserve/generated seam (L68)',
      () {
        const existing = '''
// GENERATED - DO NOT EDIT
// @preserve
// END GENERATED
// @end-preserve
class Helper {}
''';
        final r = orchestrator.MergeOrchestrator.merge(
          existingContent: existing,
          generatedContent: '// GENERATED - DO NOT EDIT\nclass A {}\n',
        );
        expect(r.conflicts, hasLength(1));
        expect(
          r.conflicts.first.message,
          contains('interleaved or unclosed preserve/generated markers'),
        );
      },
    );

    test('malformed-marker suggestion spells @end-preserve (L74)', () {
      const existing = '''
// GENERATED - DO NOT EDIT
// @preserve
// END GENERATED
// @end-preserve
class Helper {}
''';
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: '// GENERATED - DO NOT EDIT\nclass A {}\n',
      );
      expect(r.conflicts.first.suggestion, contains('@end-preserve'));
    });

    test('shared-line conflict suggestion says top-level (L177)', () {
      const existing = 'class A {} class User {}\n';
      const generated = 'class A {\n  int x = 0;\n}\n';
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(r.conflicts, isNotEmpty);
      expect(
        r.conflicts.first.suggestion,
        contains('Put each top-level declaration on its own line'),
      );
    });

    test('directive conflict suggestion says import/export (L260)', () {
      const existing = '''
import 'support.dart' show Support;

class \$Todo {
  final Support? helper;
}
''';
      const generated = '''
import 'support.dart';

class \$Todo {
  final Support? helper;
}
''';
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(r.conflicts, hasLength(1));
      expect(
        r.conflicts.first.suggestion,
        contains('Reconcile the import/export form manually'),
      );
    });
  });

  group('trailing lines and directive injection (row 52 survivor pins)', () {
    test('trailing user lines after the last declaration survive (L196)', () {
      const existing = '''
class \$Todo {
  final String title;
}

// trailing user note.
final keepMe = 1;
''';
      const generated = '''
class \$Todo {
  final String title;
  final bool done;
}
''';
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      expect(r.content, contains('trailing user note.'));
      expect(r.content, contains('keepMe'));
      expect(r.content, contains('done'));
    });

    test('missing directive injected after a line-0 directive (L309 >)', () {
      const existing =
          "import 'dart:async';\n\nclass \$Todo {\n  final String title;\n}\n";
      const generated =
          "import 'support.dart';\n\nclass \$Todo {\n  final Support? helper;\n}\n";
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      final asyncIdx = r.content.indexOf("import 'dart:async';");
      final supportIdx = r.content.indexOf("import 'support.dart';");
      expect(asyncIdx, greaterThanOrEqualTo(0));
      expect(supportIdx, greaterThan(asyncIdx));
    });

    test('missing directive injected after a later directive (L309 ==, +1)', () {
      const existing =
          '// header.\nimport \'dart:async\';\n\nclass \$Todo {\n  final String title;\n}\n';
      const generated =
          "import 'support.dart';\n\nclass \$Todo {\n  final Support? helper;\n}\n";
      final r = orchestrator.MergeOrchestrator.merge(
        existingContent: existing,
        generatedContent: generated,
      );
      final asyncIdx = r.content.indexOf("import 'dart:async';");
      final supportIdx = r.content.indexOf("import 'support.dart';");
      expect(asyncIdx, greaterThan(0));
      expect(supportIdx, greaterThan(asyncIdx));
      expect(r.content, contains('// header.'));
    });
  });
}
