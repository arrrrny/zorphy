import 'package:test/test.dart';
import 'package:zorphy/src/merge/region_parser.dart';

// Row 49 (specs/440): pins every surviving mutant from the merge-tier
// sweep of lib/src/merge/region_parser.dart. Each group names the source
// lines it guards.

String _src(List<String> lines) => lines.join('\n');

void main() {
  group('parse: preserve branch polarity (L58-L71)', () {
    test('a generated block parse is not swallowed by the preserve guard', () {
      // L58 `&&`->`||`: any non-end line enters the preserve branch first,
      // turning the GENERATED start push into a preserve push.
      final regions = RegionParser.parse(
        _src(['// GENERATED - DO NOT EDIT', 'int a = 1;', '// END GENERATED']),
      );
      expect(regions, hasLength(1));
      expect(regions.single.type, RegionType.generated);
      expect(regions.single.startLine, 0);
      expect(regions.single.endLine, 3);
    });

    test('preserve block yields a preserved region with exact bounds', () {
      // L58 `&& !(...)` polarity flip, L60 dropped push, L66 dropped add,
      // L63 flipped end-check, L64 flipped isNotEmpty all collapse this.
      final regions = RegionParser.parse(
        _src(['// @preserve', 'int a = 1;', '// @end-preserve']),
      );
      expect(regions, hasLength(1));
      expect(regions.single.type, RegionType.preserved);
      expect(regions.single.startLine, 0);
      expect(regions.single.endLine, 3);
      expect(
        regions.single.content,
        _src(['// @preserve', 'int a = 1;', '// @end-preserve']),
      );
    });

    test('comment line inside a preserve block does not close it early', () {
      // L63 `!(startsWith(preserveEnd))` fires the pop on any comment line
      // while the stack is non-empty.
      final regions = RegionParser.parse(
        _src([
          '// @preserve',
          '// interior note',
          'int a = 1;',
          '// @end-preserve',
        ]),
      );
      expect(regions, hasLength(1));
      expect(regions.single.type, RegionType.preserved);
      expect(regions.single.endLine, 4);
    });

    test('nested preserve blocks close innermost-first', () {
      final regions = RegionParser.parse(
        _src([
          '// @preserve',
          '// @preserve',
          'int a = 1;',
          '// @end-preserve',
          'int b = 2;',
          '// @end-preserve',
        ]),
      );
      expect(regions, hasLength(2));
      expect(regions[0].startLine, 0);
      expect(regions[0].endLine, 6);
      expect(regions[1].startLine, 1);
      expect(regions[1].endLine, 4);
    });
  });

  group('parse: generated branch polarity (L79-L96)', () {
    test('plain comment line between generated markers is not a start', () {
      // L79 `&&`->`||` and the `!(...)` flip push every non-end comment as
      // a generated start, so removeLast pops the wrong marker.
      final regions = RegionParser.parse(
        _src([
          '// GENERATED - DO NOT EDIT',
          '// interior note',
          'int a = 1;',
          '// END GENERATED',
        ]),
      );
      expect(regions, hasLength(1));
      expect(regions.single.type, RegionType.generated);
      expect(regions.single.startLine, 0);
      expect(regions.single.endLine, 4);
    });

    test('generated region emitted exactly once with exact bounds', () {
      // L81 dropped push, L84 flipped end-check, L85 flipped isNotEmpty,
      // L87 dropped add.
      final regions = RegionParser.parse(
        _src(['// GENERATED - DO NOT EDIT', 'int a = 1;', '// END GENERATED']),
      );
      expect(regions, hasLength(1));
      expect(regions.single.type, RegionType.generated);
      expect(regions.single.startLine, 0);
      expect(regions.single.endLine, 3);
    });

    test('END GENERATED alone produces nothing', () {
      final regions = RegionParser.parse(
        _src(['int a = 1;', '// END GENERATED']),
      );
      expect(regions, isEmpty);
    });
  });

  group('extractPreservedBlocks: end-guard (L129)', () {
    test('plain comment after an open preserve does not close a block', () {
      // `&& stack.isNotEmpty`->`||` pops on any line once the stack is
      // non-empty (and RangeError/StateError on empty-stack ends).
      final blocks = RegionParser.extractPreservedBlocks(
        _src(['// @preserve', '// interior note']),
      );
      expect(blocks, isEmpty);
    });

    test('unmatched @end-preserve does not throw and yields no block', () {
      final blocks = RegionParser.extractPreservedBlocks(
        _src(['int a = 1;', '// @end-preserve']),
      );
      expect(blocks, isEmpty);
    });
  });

  group('hasMalformedMarkers keeps agreeing with parse (L58-L96 mirror)', () {
    test('well-formed generated block is not malformed', () {
      expect(
        RegionParser.hasMalformedMarkers(
          _src([
            '// GENERATED - DO NOT EDIT',
            '// @preserve',
            '// @end-preserve',
            '// END GENERATED',
          ]),
        ),
        isFalse,
      );
    });

    test('preserve straddling the generated boundary is malformed', () {
      expect(
        RegionParser.hasMalformedMarkers(
          _src([
            '// GENERATED - DO NOT EDIT',
            '// @preserve',
            '// END GENERATED',
          ]),
        ),
        isTrue,
      );
    });
  });

  group('_lineCommentLines: string and comment awareness', () {
    test('leading tab must not clear the first-token state (L264)', () {
      // Both flips make a tab clear leadingWs, hiding the marker.
      expect(
        RegionParser.parse(
          _src(['\t// @preserve', 'int a = 1;', '// @end-preserve']),
        ),
        hasLength(1),
      );
    });

    test(
      'marker inside a double-quoted string is not a marker (string-awareness)',
      () {
        // Pins the double-quote delimiter branch (L258). The L228 `==`->`!=`
        // close flip is killed by the unterminated-apostrophe pin below, not
        // by this input — under that flip this source still parses to empty.
        expect(
          RegionParser.parse(
            _src(['var s = "// @preserve"', '// @end-preserve']),
          ),
          isEmpty,
        );
      },
    );

    test(
      'unterminated apostrophe string swallows following markers (L228, L289)',
      () {
        // Flipping the close comparison to `!=` ends the phantom string at
        // `t`, exposing the markers below; an unchecked triple probe reads
        // past end-of-line.
        expect(
          RegionParser.parse(
            _src(["don't", '// @preserve', '// @end-preserve']),
          ),
          isEmpty,
        );
      },
    );

    test(
      'unterminated single-quote escape swallows following markers (L225)',
      () {
        // `'\'` leaves the string open; a reset-to-constant close scan would
        // close it early and expose the following markers.
        expect(
          RegionParser.parse(
            _src(["'\\'", '// @preserve', '// @end-preserve']),
          ),
          isEmpty,
        );
      },
    );

    test(
      'apostrophe inside a triple string does not close it (L217, L219, L253, L289)',
      () {
        final src = _src([
          "'''don't'''",
          '// @preserve',
          'int a = 1;',
          '// @end-preserve',
        ]);
        final regions = RegionParser.parse(src);
        expect(regions, hasLength(1));
        expect(regions.single.startLine, 1);
      },
    );

    test('triple close must advance past the delimiter (L219)', () {
      // Jumping back to a constant index reopens the just-closed triple,
      // swallowing the marker lines that follow.
      final regions = RegionParser.parse(
        _src(['x', "'''a'''", '// @preserve', '// @end-preserve']),
      );
      expect(regions, hasLength(1));
    });

    test('marker inside a block comment is not a marker (L240, L246)', () {
      expect(
        RegionParser.parse(_src(['/* // @preserve */', '// @end-preserve'])),
        isEmpty,
      );
    });

    test('multiplication star does not open a block comment (L246 &&->||)', () {
      // `||` opens a block comment at the `6` of `6*7` (the lookahead `*`
      // satisfies the flipped guard), swallowing the markers on the
      // following lines.
      expect(
        RegionParser.parse(
          _src([
            'int answer = 6*7;',
            '// @preserve',
            'int a = 1;',
            '// @end-preserve',
          ]),
        ).where((r) => r.type == RegionType.preserved),
        hasLength(1),
      );
    });

    test('line ending in a lone slash does not crash (L240, L246)', () {
      // Index-offset flips read runes[j + 1] past the end.
      expect(
        () => RegionParser.parse(
          _src(['int x = 1 /', '// @preserve', '// @end-preserve']),
        ),
        returnsNormally,
      );
    });

    test('line ending in a lone quote does not crash (L289)', () {
      // `at + n.length > runes.length` is never true, so the triple check
      // runs off the end of the line.
      expect(
        () => RegionParser.parse(_src(['var broken = "', '// @preserve'])),
        returnsNormally,
      );
      expect(
        () => RegionParser.parse(_src(['a""', '// @preserve'])),
        returnsNormally,
      );
    });
  });

  group('_enclosingDeclaration range check (L281)', () {
    test('preserve block reports its enclosing declaration', () {
      final blocks = RegionParser.extractPreservedBlocks(
        _src([
          'class First {',
          '  int a = 1;',
          '}',
          'class Second {',
          '  // @preserve',
          '  int keep = 2;',
          '  // @end-preserve',
          '}',
        ]),
      );
      expect(blocks, hasLength(1));
      expect(blocks.single.enclosingDeclaration, 'Second');
    });

    test('block on a declaration body line still resolves (range floor)', () {
      final blocks = RegionParser.extractPreservedBlocks(
        _src([
          'class Only {',
          '// @preserve',
          'int keep = 1;',
          '// @end-preserve',
          '}',
        ]),
      );
      expect(blocks, hasLength(1));
      expect(blocks.single.enclosingDeclaration, 'Only');
    });

    test(
      'top-level block outside any declaration has null enclosing (L281 clamp)',
      () {
        final blocks = RegionParser.extractPreservedBlocks(
          _src(['// @preserve', 'int keep = 1;', '// @end-preserve']),
        );
        expect(blocks, hasLength(1));
        expect(blocks.single.enclosingDeclaration, isNull);
      },
    );
  });

  group('survivor pins: bounds, polarity and scanner resume (row 49)', () {
    test('generated region content spans the whole block (L92)', () {
      final regions = RegionParser.parse(
        _src(['// GENERATED - DO NOT EDIT', 'int a = 1;', '// END GENERATED']),
      );
      expect(
        regions.single.content,
        _src(['// GENERATED - DO NOT EDIT', 'int a = 1;', '// END GENERATED']),
      );
    });

    test('interior comment does not open a nested preserve (L126)', () {
      // `&&`->`||` pushes the interior comment, so the end marker pops the
      // comment and the (now non-empty) stack suppresses the real block.
      final blocks = RegionParser.extractPreservedBlocks(
        _src(['// @preserve', '// interior note', '// @end-preserve']),
      );
      expect(blocks, hasLength(1));
    });

    test('preserved block content spans the whole block (L137)', () {
      final blocks = RegionParser.extractPreservedBlocks(
        _src(['// @preserve', 'int a = 1;', '// @end-preserve']),
      );
      expect(
        blocks.single.content,
        _src(['// @preserve', 'int a = 1;', '// @end-preserve']),
      );
    });

    test('interior comment in a generated block is not malformed (L171)', () {
      // `&&`->`||` pushes the interior comment onto the generated stack, so
      // the block looks unclosed at EOF.
      expect(
        RegionParser.hasMalformedMarkers(
          _src([
            '// GENERATED - DO NOT EDIT',
            '// interior note',
            '// END GENERATED',
          ]),
        ),
        isFalse,
      );
    });

    test('an unclosed generated block is malformed (L184)', () {
      // `||`->`&&` ignores the open generated stack when the preserve stack
      // is empty.
      expect(
        RegionParser.hasMalformedMarkers(
          _src(['// GENERATED - DO NOT EDIT', 'int a = 1;']),
        ),
        isTrue,
      );
    });

    test('escaped quote keeps a single-quoted string open (L224)', () {
      // `==`->`!=` (and the negated guard) ends the string at the escaped
      // quote, exposing the markers below.
      final regions = RegionParser.parse(
        _src([
          "var s = 'a\\'b';",
          '// @preserve',
          'int a = 1;',
          '// @end-preserve',
        ]),
      );
      expect(regions, hasLength(1));
    });

    test('division slash does not open a block comment (L246)', () {
      // `==`->`!=` (and the chain negations) open a block comment at the
      // space after a division slash, swallowing the markers below.
      final regions = RegionParser.parse(
        _src([
          'int x = a / b;',
          '// @preserve',
          'int a = 1;',
          '// @end-preserve',
        ]),
      );
      expect(
        regions.where((r) => r.type == RegionType.preserved),
        hasLength(1),
      );
    });

    test('block comment resumes past its opening delimiter (L248)', () {
      // `j += 2`->`j = 2` resumes at an absolute index: `/*/` then closes at
      // the `*/` the real scan (past the opener) never sees, exposing the
      // markers that the correct scan leaves inside the block comment.
      final regions = RegionParser.parse(
        _src(['x /*/', '// @preserve', 'int a = 1;', '// @end-preserve', '*/']),
      );
      expect(regions, isEmpty);
    });

    test('triple string after a prefix resumes past the delimiter (L256)', () {
      // `j += 3`->`j = 3` resumes at an absolute index, reopening a phantom
      // single-quote string that swallows the markers below.
      final regions = RegionParser.parse(
        _src(["a''''''", '// @preserve', '// @end-preserve']),
      );
      expect(regions, hasLength(1));
    });

    test('double quote inside single-quoted string is literal (L258)', () {
      // `==`->`!=` flips the delimiter for a single quote to `"`, closing
      // the string early and reopening it to swallow the markers below.
      final regions = RegionParser.parse(
        _src([
          "var s = 'a\"b';",
          '// @preserve',
          'int a = 1;',
          '// @end-preserve',
        ]),
      );
      expect(regions, hasLength(1));
    });

    test('block starting on the line after a declaration is not enclosed', () {
      // `_enclosingDeclaration` upper bound: a preserve block whose first
      // line is a declaration's exclusive end line is outside it. Guards the
      // `end - 1` clamp against an `end + 1` drift.
      final blocks = RegionParser.extractPreservedBlocks(
        _src(['class A {', '}', '// @preserve', '// @end-preserve']),
      );
      expect(blocks, hasLength(1));
      expect(blocks.single.enclosingDeclaration, isNull);
    });
  });
}
