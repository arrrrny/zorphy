import 'package:test/test.dart';
import 'package:zorphy_migrator/src/model.dart';
import 'package:zorphy_migrator/src/rewriter.dart';

FreezedClassModel _model({
  bool migratable = true,
  int start = 0,
  int end = 10,
}) {
  return FreezedClassModel(
    name: 'C',
    filePath: 'lib/c.dart',
    typeParameters: const [],
    fields: const [],
    variants: const [],
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: !migratable,
    manualItems: const [],
    spanStart: start,
    spanEnd: end,
  );
}

void main() {
  final rw = Rewriter();

  group('applySpans', () {
    test('no replacements returns the source unchanged', () {
      expect(rw.applySpans('0123456789', const []), '0123456789');
    });

    test('spans apply in reverse offset order regardless of input order', () {
      final out = rw.applySpans('0123456789', const [
        SpanReplacement(6, 8, 'Z'),
        SpanReplacement(1, 3, 'XY'),
      ]);
      expect(out, '0XY345Z89');
    });

    test('input list is not mutated', () {
      const list = [SpanReplacement(0, 2, 'A')];
      rw.applySpans('0123456789', list);
      expect(list.length, 1);
      expect(list.first.start, 0);
    });
  });

  group('unifiedDiff', () {
    test('identical inputs produce an empty diff', () {
      expect(rw.unifiedDiff('a\nb\nc', 'a\nb\nc', 'p.dart'), isEmpty);
    });

    test('headers name the path on both sides', () {
      final d = rw.unifiedDiff('a\nold\nb', 'a\nnew\nb', 'lib/x.dart');
      expect(d, contains('--- a/lib/x.dart\n+++ b/lib/x.dart'));
    });

    test('single change renders one hunk with 3 lines of context', () {
      final a = List.generate(10, (i) => 'line$i').join('\n');
      final b = List.generate(10, (i) => i == 4 ? 'CHANGED' : 'line$i')
          .join('\n');
      final d = rw.unifiedDiff(a, b, 'p');
      expect(d, contains('@@ -2,7 +2,7 @@'));
      expect(d, contains('-line4\n'));
      expect(d, contains('+CHANGED\n'));
      expect(d, contains(' line3\n'));
      expect(d, contains(' line5\n'));
      expect('\n@@'.allMatches(d).length, 1);
    });

    test('tail deletion emits minus ops', () {
      final d = rw.unifiedDiff('x\ny\nz', 'x', 'p');
      expect(
        d,
        '--- a/p\n'
        '+++ b/p\n'
        '@@ -1,3 +1,1 @@\n'
        ' x\n'
        '-y\n'
        '-z\n',
      );
    });

    test('tail insertion emits plus ops', () {
      final d = rw.unifiedDiff('x', 'x\ny\nz', 'p');
      expect(
        d,
        '--- a/p\n'
        '+++ b/p\n'
        '@@ -1,1 +1,3 @@\n'
        ' x\n'
        '+y\n'
        '+z\n',
      );
    });

    test('two distant changes split into two hunks', () {
      final a = List.generate(20, (i) => 'l$i').join('\n');
      final lines = List.generate(20, (i) => 'l$i');
      lines[1] = 'A1';
      lines[15] = 'A15';
      final d = rw.unifiedDiff(a, lines.join('\n'), 'p');
      expect('\n@@'.allMatches(d).length, 2);
      expect(d, contains('-l1\n+A1\n'));
      expect(d, contains('-l15\n+A15\n'));
    });

    test('nearby changes merge into one hunk', () {
      final a = List.generate(20, (i) => 'l$i').join('\n');
      final lines = List.generate(20, (i) => 'l$i');
      lines[2] = 'A2';
      lines[7] = 'A7';
      final d = rw.unifiedDiff(a, lines.join('\n'), 'p');
      expect('\n@@'.allMatches(d).length, 1);
    });

    test('replacement tie-break removes old before adding new', () {
      final d = rw.unifiedDiff('x\ny', 'y\nx', 'p');
      final minus = d.indexOf('-x');
      final plus = d.indexOf('+x');
      expect(minus, greaterThan(0));
      expect(plus, greaterThan(minus));
    });

    test('hunk header counts exclude the opposite side', () {
      // one old line replaced by two new lines; the hunk start clamp keeps
      // leading context inside the hunk that touches line 1
      final d = rw.unifiedDiff('a\nb\nc', 'a\nb1\nb2\nc', 'p');
      expect(
        d,
        '--- a/p\n'
        '+++ b/p\n'
        '@@ -1,3 +1,4 @@\n'
        ' a\n'
        '-b\n'
        '+b1\n'
        '+b2\n'
        ' c\n',
      );
    });
  });

  group('replacementsFor', () {
    test('skips non-migratable models and keeps spans/order', () {
      final calls = <String>[];
      final list = [
        _model(start: 5, end: 15),
        _model(migratable: false, start: 20, end: 30),
        _model(start: 40, end: 50),
      ];
      final spans = replacementsFor(list, (m) {
        calls.add('${m.spanStart}-${m.spanEnd}');
        return 'X';
      });
      expect(spans.length, 2);
      expect(spans[0].start, 5);
      expect(spans[0].end, 15);
      expect(spans[1].start, 40);
      expect(calls, ['5-15', '40-50']);
    });

    test('empty model list yields no spans', () {
      expect(replacementsFor(const [], (m) => 'X'), isEmpty);
    });
  });
}
