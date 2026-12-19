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
}
