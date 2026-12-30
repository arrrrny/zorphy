import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';
import 'package:zorphy_migrator/src/rewriter.dart';

/// `line1 … line<N>`, one line each — a document whose every line is
/// distinguishable, so a wrong line number or a dropped context line is a
/// visible diff.
String lines(int count) =>
    List.generate(count, (i) => 'line${i + 1}').join('\n');

/// Replaces the first line equal to [from] with [to].
String replace(String source, String from, String to) =>
    source.replaceFirst(RegExp('^$from\$', multiLine: true), to);

/// Joins [expected] lines into the document `unifiedDiff` returns (it ends
/// with a newline).
String doc(List<String> expected) => expected.join('\n');

/// The two `---`/`+++` headers a diff opens with.
const _headers = <String>['--- a/lib/x.dart', '+++ b/lib/x.dart'];

void main() {
  group('Rewriter.applySpans', () {
    test('an empty replacement list leaves the source untouched', () {
      expect(Rewriter().applySpans('AAA BBB CCC', const []), 'AAA BBB CCC');
    });

    test(
      'spans apply in reverse offset order, so earlier ranges stay valid',
      () {
        // The second span is longer than the text it replaces. Applying the
        // spans in source order would shift the first range and corrupt it —
        // only reverse-offset application yields the expected document.
        final revised = Rewriter().applySpans('AAA BBB CCC', const [
          SpanReplacement(8, 11, 'three'),
          SpanReplacement(0, 3, 'one-and-a-half'),
        ]);

        expect(revised, 'one-and-a-half BBB three');
      },
    );

    test('a single span replaces exactly its half-open range', () {
      expect(
        Rewriter().applySpans('AAA BBB CCC', const [
          SpanReplacement(4, 7, 'middle'),
        ]),
        'AAA middle CCC',
      );
    });
  });

  group('Rewriter.unifiedDiff', () {
    test('identical documents produce no diff at all', () {
      expect(Rewriter().unifiedDiff(lines(10), lines(10), 'lib/x.dart'), '');
    });

    test('one changed line is shown with three lines of context', () {
      final original = lines(10);
      final revised = replace(original, 'line5', 'LINE5');

      expect(
        Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -2,7 +2,7 @@',
          ' line2',
          ' line3',
          ' line4',
          '-line5',
          '+LINE5',
          ' line6',
          ' line7',
          ' line8',
          '',
        ]),
      );
    });

    test('a change on the first line starts the hunk at line 1', () {
      final original = lines(10);
      final revised = replace(original, 'line1', 'LINE1');

      expect(
        Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -1,4 +1,4 @@',
          '-line1',
          '+LINE1',
          ' line2',
          ' line3',
          ' line4',
          '',
        ]),
      );
    });

    test('a change on the last line keeps its leading context', () {
      final original = lines(10);
      final revised = replace(original, 'line10', 'LINE10');

      expect(
        Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -7,4 +7,4 @@',
          ' line7',
          ' line8',
          ' line9',
          '-line10',
          '+LINE10',
          '',
        ]),
      );
    });

    test('changes far apart split into one hunk per change site', () {
      final original = lines(24);
      final revised = replace(
        replace(original, 'line2', 'LINE2'),
        'line20',
        'LINE20',
      );

      expect(
        Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -1,5 +1,5 @@',
          ' line1',
          '-line2',
          '+LINE2',
          ' line3',
          ' line4',
          ' line5',
          '@@ -17,7 +17,7 @@',
          ' line17',
          ' line18',
          ' line19',
          '-line20',
          '+LINE20',
          ' line21',
          ' line22',
          ' line23',
          '',
        ]),
      );
    });

    test('a gap of exactly two contexts merges into a single hunk', () {
      // line5 and line12 are 6 unchanged lines apart — the boundary case
      // that must still merge (one hunk), never split.
      final original = lines(24);
      final revised = replace(
        replace(original, 'line5', 'LINE5'),
        'line12',
        'LINE12',
      );
      final diff = Rewriter().unifiedDiff(original, revised, 'lib/x.dart');

      expect(
        diff,
        doc([
          ..._headers,
          '@@ -2,14 +2,14 @@',
          ' line2',
          ' line3',
          ' line4',
          '-line5',
          '+LINE5',
          ' line6',
          ' line7',
          ' line8',
          ' line9',
          ' line10',
          ' line11',
          '-line12',
          '+LINE12',
          ' line13',
          ' line14',
          ' line15',
          '',
        ]),
      );
      expect('\n@@ '.allMatches('\n$diff').length, 1);
    });

    test('one line past the merge window splits into two hunks', () {
      // line5 and line13 are 7 unchanged lines apart: one more than two
      // contexts, so the hunk must break here.
      final original = lines(24);
      final revised = replace(
        replace(original, 'line5', 'LINE5'),
        'line13',
        'LINE13',
      );
      final diff = Rewriter().unifiedDiff(original, revised, 'lib/x.dart');

      expect(
        diff,
        doc([
          ..._headers,
          '@@ -2,7 +2,7 @@',
          ' line2',
          ' line3',
          ' line4',
          '-line5',
          '+LINE5',
          ' line6',
          ' line7',
          ' line8',
          '@@ -10,7 +10,7 @@',
          ' line10',
          ' line11',
          ' line12',
          '-line13',
          '+LINE13',
          ' line14',
          ' line15',
          ' line16',
          '',
        ]),
      );
      expect('\n@@ '.allMatches('\n$diff').length, 2);
    });

    test('an appended line is a pure insertion hunk at the tail', () {
      final original = lines(10);

      expect(
        Rewriter().unifiedDiff(original, '$original\nline11', 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -8,3 +8,4 @@',
          ' line8',
          ' line9',
          ' line10',
          '+line11',
          '',
        ]),
      );
    });

    test('truncating the document is a deletion hunk with no tail', () {
      final original = lines(10);

      expect(
        Rewriter().unifiedDiff(original, 'line1\nline2\nline3', 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -1,10 +1,3 @@',
          ' line1',
          ' line2',
          ' line3',
          '-line4',
          '-line5',
          '-line6',
          '-line7',
          '-line8',
          '-line9',
          '-line10',
          '',
        ]),
      );
    });

    test('a 2-for-3 replacement counts old and new lines separately', () {
      final diff = Rewriter().unifiedDiff(
        'a\nb\nc\nd\ne\nf\ng\nh',
        'a\nb\nX\nY\nZ\ne\nf\ng\nh',
        'lib/x.dart',
      );

      expect(
        diff,
        doc([
          ..._headers,
          '@@ -1,7 +1,8 @@',
          ' a',
          ' b',
          '-c',
          '-d',
          '+X',
          '+Y',
          '+Z',
          ' e',
          ' f',
          ' g',
          '',
        ]),
      );
    });

    test('an LCS tie that prefers a deletion keeps the matched line', () {
      // `table[i + 1][j] > table[i][j + 1]` here: the tie-break must delete
      // `X` so the following `A` can match, not insert `A` first.
      final diff = Rewriter().unifiedDiff('X\nA', 'A\nY', 'lib/x.dart');

      expect(diff, contains('-X\n A\n+Y'));
      expect(diff, isNot(contains('+A')));
      expect(diff, isNot(contains('-A')));
    });

    test('a hunk keeps three lines of trailing context', () {
      final original = [for (var i = 0; i < 12; i++) 'line$i'].join('\n');
      final revised = original.replaceFirst('line4', 'changed');

      final diff = Rewriter().unifiedDiff(original, revised, 'lib/x.dart');

      expect(diff, contains(' line5'));
      expect(diff, contains(' line6'));
      expect(diff, contains(' line7'));
      expect(diff, isNot(contains(' line8')));
    });

    test('a change two lines before the tail stays inside the document', () {
      // `end - lastChange == 3` here: a stop computed as `lastChange + 4`
      // would run past the end of the op list.
      final diff = Rewriter().unifiedDiff(
        'a\nb\nc\nd\ne',
        'a\nb\nX\nd\ne',
        'lib/x.dart',
      );

      expect(
        diff,
        doc([
          ..._headers,
          '@@ -1,5 +1,5 @@',
          ' a',
          ' b',
          '-c',
          '+X',
          ' d',
          ' e',
          '',
        ]),
      );
    });
  });

  group('Rewriter.unifiedDiff large localized edit', () {
    test('uses trimmed slices to bound the LCS table allocation', () {
      final source = File('lib/src/rewriter.dart').readAsStringSync();

      expect(source, contains('final table = _lcsTable(ma, mb);'));
      expect(source, isNot(contains('final table = _lcsTable(a, b);')));
    });

    test('a 30k-line document with one localized edit diffs only the hunk', () {
      // Regression for #1594: the LCS table must be built only for the
      // changed hunk, not the whole 30k x 30k document (~7G ints on the old
      // implementation — the reported O(m*n) allocation).
      final original = lines(30000);
      final revised = replace(original, 'line15000', 'LINE15000');

      expect(
        Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
        doc([
          ..._headers,
          '@@ -14997,7 +14997,7 @@',
          ' line14997',
          ' line14998',
          ' line14999',
          '-line15000',
          '+LINE15000',
          ' line15001',
          ' line15002',
          ' line15003',
          '',
        ]),
      );
    });

    test(
      'a 1k-line document with a middle change splices prefix and suffix',
      () {
        // Fast unit pin of the trim splice: long common prefix AND suffix,
        // one change in the middle — the diff must equal the untrimmed result.
        final original = lines(1000);
        final revised = replace(original, 'line500', 'LINE500');

        expect(
          Rewriter().unifiedDiff(original, revised, 'lib/x.dart'),
          doc([
            ..._headers,
            '@@ -497,7 +497,7 @@',
            ' line497',
            ' line498',
            ' line499',
            '-line500',
            '+LINE500',
            ' line501',
            ' line502',
            ' line503',
            '',
          ]),
        );
      },
    );
  });

  group('Rewriter.ensureJsonAnnotationImport', () {
    const import = "import 'package:json_annotation/json_annotation.dart';";

    test('a source without @JsonKey is untouched', () {
      const source =
          "import 'package:zorphy_annotation/zorphy_annotation.dart';";
      expect(Rewriter().ensureJsonAnnotationImport(source), source);
    });

    test('a surviving @JsonKey gets the import after the last import', () {
      const source =
          "import 'package:freezed_annotation/freezed_annotation.dart';\n"
          "\n"
          "@ZorphyValue()\n"
          "abstract class \$User {\n"
          "  @JsonKey(name: 'created_at')\n"
          "  DateTime get createdAt;\n"
          "}";
      final revised = Rewriter().ensureJsonAnnotationImport(source);
      expect(revised, contains(import));
      expect(
        revised.indexOf(import),
        greaterThan(revised.indexOf('freezed_annotation')),
      );
      expect(revised, contains("@JsonKey(name: 'created_at')"));
    });

    test('an existing json_annotation import is not duplicated', () {
      const source =
          "import 'package:json_annotation/json_annotation.dart';\n"
          "\n"
          "@JsonKey(name: 'x')\n"
          "String get x;";
      final revised = Rewriter().ensureJsonAnnotationImport(source);
      expect(
        RegExp(
          "^import 'package:json_annotation/",
          multiLine: true,
        ).allMatches(revised),
        hasLength(1),
      );
    });

    test('a part file gets no directive (its library owns the imports)', () {
      const source =
          "part of 'models.dart';\n"
          "\n"
          "@JsonKey(name: 'x')\n"
          "String get x;";
      expect(Rewriter().ensureJsonAnnotationImport(source), source);
    });
  });

  group('replacementsFor', () {
    FreezedClassModel model({
      required String name,
      required int start,
      required int end,
      bool unfreezed = false,
    }) => FreezedClassModel(
      name: name,
      filePath: '/x/a.dart',
      typeParameters: const [],
      fields: const [],
      variants: const [],
      hasFromJson: false,
      hasToJson: false,
      isUnfreezed: unfreezed,
      manualItems: const [],
      spanStart: start,
      spanEnd: end,
    );

    test('migratable models map onto their own span, in input order', () {
      final spans = replacementsFor([
        model(name: 'A', start: 0, end: 10),
        model(name: 'B', start: 20, end: 30),
      ], (m) => '${m.name}!');

      expect(spans, hasLength(2));
      expect(spans[0].start, 0);
      expect(spans[0].end, 10);
      expect(spans[0].replacement, 'A!');
      expect(spans[1].start, 20);
      expect(spans[1].end, 30);
      expect(spans[1].replacement, 'B!');
    });

    test('a non-migratable model contributes no replacement', () {
      final spans = replacementsFor([
        model(name: 'A', start: 0, end: 10),
        model(name: 'U', start: 20, end: 30, unfreezed: true),
      ], (m) => '${m.name}!');

      expect(spans.map((s) => s.replacement), ['A!']);
    });
  });
}
