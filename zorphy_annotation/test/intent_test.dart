// Tests for the canonical intent form (#1197): the walk is bounded and
// cycle-safe, folds the two zeros together, and keeps `int` and `double` apart.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// [levels] nested lists around a leaf string.
Object? _nested(int levels) {
  Object? value = 'leaf';
  for (var i = 0; i < levels; i++) {
    value = <Object?>[value];
  }
  return value;
}

void main() {
  group('ZorphyIntentDigest zero normalization (#1197)', () {
    test('negative zero and positive zero digest alike', () {
      expect(
        ZorphyIntentDigest.compute('N', <String, Object?>{'amount': -0.0}),
        ZorphyIntentDigest.compute('N', <String, Object?>{'amount': 0.0}),
      );
      expect(
        ZorphyIntentDigest.canonicalJson('N', <String, Object?>{
          'amount': -0.0,
        }),
        ZorphyIntentDigest.canonicalJson('N', <String, Object?>{'amount': 0.0}),
      );
    });

    test('negative zero nested in a collection is normalized too', () {
      expect(
        ZorphyIntentDigest.compute('N', <String, Object?>{
          'v': <Object?>[-0.0],
        }),
        ZorphyIntentDigest.compute('N', <String, Object?>{
          'v': <Object?>[0.0],
        }),
      );
    });

    test('int zero and double zero stay distinct', () {
      expect(
        ZorphyIntentDigest.compute('N', <String, Object?>{'v': 0}),
        isNot(ZorphyIntentDigest.compute('N', <String, Object?>{'v': 0.0})),
      );
      expect(
        ZorphyIntentDigest.canonicalJson('N', <String, Object?>{'v': 0}),
        '{"fields":{"v":0},"intentName":"N"}',
      );
      expect(
        ZorphyIntentDigest.canonicalJson('N', <String, Object?>{'v': 0.0}),
        '{"fields":{"v":0.0},"intentName":"N"}',
      );
    });
  });

  group('ZorphyIntentDigest cycle detection (#1197)', () {
    test(
      'a self-referential list is an ArgumentError, not a stack overflow',
      () {
        final list = <Object?>[];
        list.add(list);
        expect(
          () => ZorphyIntentDigest.compute('N', <String, Object?>{'v': list}),
          throwsA(isA<ArgumentError>()),
        );
      },
    );

    test('a self-referential map is an ArgumentError', () {
      final map = <String, Object?>{};
      map['self'] = map;
      expect(
        () => ZorphyIntentDigest.compute('N', <String, Object?>{'v': map}),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a shared subtree is not a cycle', () {
      final shared = <int>[1, 2];
      expect(
        ZorphyIntentDigest.compute('N', <String, Object?>{
          'a': shared,
          'b': shared,
        }),
        isNotEmpty,
      );
    });
  });

  group('ZorphyIntentDigest depth bound (#1197)', () {
    // `canonicalJson` wraps the payload as {'intentName': …, 'fields': …}, so
    // the field value's outermost container sits at depth 2 and a value nested
    // `n` levels reaches depth `n + 1`. The bound rejects depth > maxDepth.
    test('nesting at the bound is accepted', () {
      expect(
        ZorphyIntentDigest.compute('N', <String, Object?>{
          'v': _nested(zorphyWireMaxDepth - 1),
        }),
        isNotEmpty,
      );
    });

    test('nesting one past the bound is rejected', () {
      expect(
        () => ZorphyIntentDigest.compute('N', <String, Object?>{
          'v': _nested(zorphyWireMaxDepth),
        }),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('ZorphyIntentDigest UTF-8 key order (#1446)', () {
    test('sorts map keys by UTF-8 bytes, not UTF-16 code units', () {
      // U+E000 (BMP) vs U+1F600 (supplementary plane). UTF-16 code units put
      // the surrogate pair first (0xD83D < 0xE000); UTF-8 bytes put U+E000
      // first (0xEE 0x80 0x80 < 0xF0 0x9F 0x98 0x80). The documented contract
      // is UTF-8, so U+E000 must come first in the canonical payload.
      const supplementary = '\u{1F600}';
      const bmp = '\uE000';
      final canonical = ZorphyIntentDigest.canonicalJson('N', {
        supplementary: 1,
        bmp: 2,
      });
      final bmpIdx = canonical.indexOf(bmp);
      final supplementaryIdx = canonical.indexOf(supplementary);
      expect(bmpIdx, greaterThan(-1), reason: 'both keys must appear');
      expect(
        bmpIdx,
        lessThan(supplementaryIdx),
        reason:
            'UTF-8 byte order puts U+E000 (EE 80 80) before U+1F600 '
            '(F0 9F 98 80); UTF-16 order would invert this',
      );
    });

    test('BMP-only keys still sort alphabetically (no regression)', () {
      expect(
        ZorphyIntentDigest.canonicalJson('N', {'c': 3, 'a': 1, 'b': 2}),
        '{"fields":{"a":1,"b":2,"c":3},"intentName":"N"}',
      );
    });
  });

  group('ZorphyIntentDigest whole-number double form (#1446)', () {
    test('a whole double keeps the .0 form and stays distinct from int', () {
      expect(
        ZorphyIntentDigest.canonicalJson('N', {'v': 2.0}),
        contains('"v":2.0'),
      );
      expect(
        ZorphyIntentDigest.canonicalJson('N', {'v': 100.0}),
        contains('"v":100.0'),
      );
      expect(
        ZorphyIntentDigest.canonicalJson('N', {'v': 2.0}),
        isNot(ZorphyIntentDigest.canonicalJson('N', {'v': 2})),
      );
    });

    test('a non-whole double is unchanged', () {
      expect(
        ZorphyIntentDigest.canonicalJson('N', {'v': 2.5}),
        contains('"v":2.5'),
      );
    });
  });

  group('ZorphyIntentDigest maxDepth exposure (#1446)', () {
    test('compute accepts an explicit maxDepth, defaulting to zorphyWireMaxDepth', () {
      final shallow = <String, Object?>{'v': _nested(4)};
      // an explicit bound the payload exceeds rejects it (the field value
      // container sits at depth >= 2, deeper than maxDepth 1)
      expect(
        () => ZorphyIntentDigest.compute('N', shallow, maxDepth: 1),
        throwsA(isA<ArgumentError>()),
      );
      // the explicit default equals the omitted default and accepts the payload
      expect(
        ZorphyIntentDigest.compute('N', shallow, maxDepth: zorphyWireMaxDepth),
        ZorphyIntentDigest.compute('N', shallow),
      );
    });

    test('canonicalJson accepts an explicit maxDepth', () {
      final shallow = <String, Object?>{'v': _nested(4)};
      expect(
        () => ZorphyIntentDigest.canonicalJson('N', shallow, maxDepth: 1),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        ZorphyIntentDigest.canonicalJson(
          'N',
          shallow,
          maxDepth: zorphyWireMaxDepth,
        ),
        ZorphyIntentDigest.canonicalJson('N', shallow),
      );
    });
  });
}
