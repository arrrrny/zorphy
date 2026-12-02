import 'package:test/test.dart';
import 'package:zorphy/src/merge/merge_strategy.dart';
import 'package:zorphy/src/merge/region_parser.dart';

// Row 50 (specs/440): pins every surviving mutant from the merge-tier
// sweep of lib/src/merge/merge_strategy.dart. Groups name the lines they
// guard.

String _src(List<String> lines) => lines.join('\n');

List<SourceRegion> _regions(String source) => RegionParser.parse(source);

void main() {
  group('quick path (L35, L37)', () {
    test('empty existing content takes the quick path even with regions', () {
      // L35 `||` -> `&&` would fall through to the slow loop and report a
      // conflict instead of a full-replacement diff.
      final result = MergeStrategy.merge(
        existingContent: '',
        generatedContent: 'class A {}\n',
        regions: [
          const SourceRegion(
            startLine: 0,
            endLine: 3,
            type: RegionType.generated,
            content: 'stale',
          ),
        ],
      );
      expect(result.diffSummary, contains('+ class A {}'));
      expect(result.conflicts, isEmpty);
    });

    test('identical formatted content reports unchanged', () {
      final result = MergeStrategy.merge(
        existingContent: 'class A {}\n',
        generatedContent: 'class A {}\n',
        regions: const [],
      );
      expect(result.hasChanges, isFalse);
      expect(result.content, 'class A {}\n');
    });

    test(
      'empty vs empty is NOT unchanged (formatter normalizes to newline)',
      () {
        // Pins the L37 equality check running on the FORMATTED output:
        // _safeFormat('') yields '\n', so the unchanged branch is skipped.
        final result = MergeStrategy.merge(
          existingContent: '',
          generatedContent: '',
          regions: const [],
        );
        expect(result.hasChanges, isTrue);
        expect(result.content, '\n');
      },
    );
  });

  group('user-code emission (L75, L78)', () {
    const existing = [
      "import 'dart:async';",
      '',
      '// GENERATED - DO NOT EDIT',
      'class A {',
      '  int x = 1;',
      '}',
      '// END GENERATED',
      '',
      'int trailing = 3;',
    ];

    test('code before and after the generated region survives the merge', () {
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class A {',
          '  int x = 5;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(result.content, contains("import 'dart:async';"));
      expect(result.content, contains('int trailing = 3;'));
      expect(result.content, contains('int x = 5;'));
      expect(result.hasChanges, isTrue);
    });
  });

  group('replacement bookkeeping (L112, L115)', () {
    const existing = [
      '// GENERATED - DO NOT EDIT',
      'class A {',
      '  int x = 1;',
      '}',
      '// END GENERATED',
    ];

    test('changed replacement records the region line number', () {
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class A {',
          '  int x = 5;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(
        result.diffSummary,
        contains('Replaced generated block at line 1'),
      );
    });

    test('identical replacement records no diff entry', () {
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src(existing),
        regions: _regions(_src(existing)),
      );
      expect(result.diffSummary, isNot(contains('Replaced generated block')));
    });
  });

  group('conflict message (L123)', () {
    test('unmatched existing block reports its 1-based line', () {
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  int x = 1;',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class B {',
          '  int b = 2;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(result.conflicts, hasLength(1));
      expect(
        result.conflicts.single.message,
        contains('Generated block at line 1 has no matching generated content'),
      );
    });
  });

  group('unmatched generated blocks are appended (L150, L151)', () {
    test('second generated block lands with its 1-based index', () {
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  int x = 1;',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class A {',
          '  int x = 5;',
          '}',
          '// END GENERATED',
          '// GENERATED - DO NOT EDIT',
          'class C {',
          '  int c = 1;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(
        result.diffSummary,
        contains('Appended unmatched generated block 2'),
      );
      expect(result.content, contains('class C'));
    });
  });

  group('correspondence matching (L203)', () {
    test('declaration-free existing region still receives the block', () {
      // `names.isEmpty ||` -> `&&` breaks the sole-assignment escape hatch.
      const existing = [
        '// GENERATED - DO NOT EDIT',
        '// nothing here yet',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class A {',
          '  int x = 1;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(result.conflicts, isEmpty);
      expect(result.content, contains('class A'));
    });

    test('declaration-free generated region matches any existing block', () {
      // Dropping `|| rNames.isEmpty` sends this to a conflict instead.
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  int x = 1;',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          '// note',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(result.conflicts, isEmpty);
      expect(result.content, contains('// note'));
    });
  });

  group('markerless fallback (L221, L231)', () {
    test('generated declarations are matched and wrapped', () {
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  int x = 1;',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: 'class A {\n  int y = 7;\n}\n',
        regions: _regions(_src(existing)),
      );
      expect(result.conflicts, isEmpty);
      expect(result.content, contains('int y = 7;'));
    });
  });

  group('preserved-block splicing (L272, L273, L304, L316)', () {
    test('top-level preserved block is inserted before the end marker', () {
      // L272 flip, L273 drop, and L304 `!=` all place the block after the
      // closing brace or lose it.
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  int x = 1;',
        '}',
        '// @preserve',
        'int keep = 2;',
        '// @end-preserve',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class A {',
          '  int x = 1;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      final content = result.content;
      expect(content, contains('int keep = 2;'));
      expect(
        content.indexOf('int keep = 2;'),
        lessThan(content.indexOf('// END GENERATED')),
      );
      expect(content, contains('class A {\n  int x = 1;\n}'));
    });
  });

  group('enclosing-declaration restoration (L286, L288, L316, L319)', () {
    test('preserved method returns to its own class, not another', () {
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class B {',
        '  int b = 1;',
        '}',
        'class A {',
        '  // @preserve',
        '  int keep = 2;',
        '  // @end-preserve',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          'class B {',
          '  int b = 9;',
          '}',
          'class A {',
          '  int a = 8;',
          '}',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      final content = result.content;
      expect(
        content.indexOf('int keep = 2;'),
        greaterThan(content.indexOf('int a = 8;')),
      );
      expect(
        content.indexOf('int keep = 2;'),
        lessThan(content.indexOf('// END GENERATED')),
      );
    });

    test('block whose class vanished is appended instead of dropped', () {
      // L288 dropped addAll and L316 flipped null-guard both lose or mis-
      // place the block.
      const existing = [
        '// GENERATED - DO NOT EDIT',
        'class A {',
        '  // @preserve',
        '  int keep = 2;',
        '  // @end-preserve',
        '}',
        '// END GENERATED',
      ];
      final result = MergeStrategy.merge(
        existingContent: _src(existing),
        generatedContent: _src([
          '// GENERATED - DO NOT EDIT',
          '// note',
          '// END GENERATED',
        ]),
        regions: _regions(_src(existing)),
      );
      expect(result.content, contains('int keep = 2;'));
    });
  });

  group('_simpleDiff line walk (L351-L359)', () {
    test('changed middle line prints minus then plus', () {
      final result = MergeStrategy.merge(
        existingContent: 'a\nb',
        generatedContent: 'a\nc',
        regions: const [],
      );
      expect(result.diffSummary, '- b\n+ c');
    });

    test('shorter existing adds plus lines only', () {
      final result = MergeStrategy.merge(
        existingContent: 'a',
        generatedContent: 'a\nb',
        regions: const [],
      );
      expect(result.diffSummary, '+ b');
    });

    test('longer existing emits minus lines only', () {
      final result = MergeStrategy.merge(
        existingContent: 'a\nb',
        generatedContent: 'a',
        regions: const [],
      );
      expect(result.diffSummary, '- b');
    });
  });
}
