// Regression tests for #1197: `MapPatchDelta.diff` compares values by
// CONTENT, not identity, so a nested collection rebuilt with the same contents
// is not a change.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('MapPatchDelta.diff compares values deeply (#1197)', () {
    test('a content-equal nested list value is unchanged', () {
      final previous = <String, List<int>>{
        'a': <int>[1, 2],
      };
      final next = <String, List<int>>{
        'a': <int>[1, 2],
      };
      expect(
        MapPatchDelta.diff<String, List<int>>(previous, next).isEmpty,
        isTrue,
      );
    });

    test('a content-equal nested map value is unchanged', () {
      final previous = <String, Map<String, int>>{
        'a': <String, int>{'x': 1},
      };
      final next = <String, Map<String, int>>{
        'a': <String, int>{'x': 1},
      };
      expect(
        MapPatchDelta.diff<String, Map<String, int>>(previous, next).isEmpty,
        isTrue,
      );
    });

    test('a changed nested value is one put', () {
      final previous = <String, List<int>>{
        'a': <int>[1, 2],
        'b': <int>[3],
      };
      final next = <String, List<int>>{
        'a': <int>[1, 2],
        'b': <int>[4],
      };
      final delta = MapPatchDelta.diff<String, List<int>>(previous, next);
      expect(delta.ops, hasLength(1));
      final op = delta.ops.single;
      expect(op, isA<MapPut<String, List<int>>>());
      expect((op as MapPut<String, List<int>>).key, 'b');
    });

    test('a dropped key is still a removal', () {
      final previous = <String, List<int>>{
        'a': <int>[1],
        'b': <int>[2],
      };
      final next = <String, List<int>>{
        'a': <int>[1],
      };
      final delta = MapPatchDelta.diff<String, List<int>>(previous, next);
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<MapRemove<String, List<int>>>());
    });

    test('diff is idempotent: re-diffing the applied result is empty', () {
      final previous = <String, List<int>>{
        'a': <int>[1, 2],
      };
      final next = <String, List<int>>{
        'a': <int>[1, 3],
        'b': <int>[4],
      };
      final delta = MapPatchDelta.diff<String, List<int>>(previous, next);
      expect(delta.apply(previous), next);
      expect(
        MapPatchDelta.diff<String, List<int>>(
          next,
          delta.apply(previous),
        ).isEmpty,
        isTrue,
      );
    });
  });

  group('MapPatchDelta.apply keeps one working copy (#1591)', () {
    test('a multi-op map delta folds into one working map', () {
      const e = 200;
      const k = 200;
      final target = <_KeyCounter, int>{
        for (var i = 0; i < e; i++) _KeyCounter(i): i,
      };
      final ops = <MapPatchOp<_KeyCounter, int>>[
        for (var i = 0; i < k; i++) ...[
          MapPatchOp<_KeyCounter, int>.remove(_KeyCounter(i)),
          MapPatchOp<_KeyCounter, int>.put(_KeyCounter(e + i), i),
        ],
      ];
      final delta = MapPatchDelta<_KeyCounter, int>(ops);
      _KeyCounter.hc = 0;
      final result = delta.apply(target);
      final hc = _KeyCounter.hc;
      expect(
        hc,
        lessThan(10 * e + 10 * k),
        reason: 'one working map; the old per-op rebuild is O(K*E) hashes',
      );
      expect(result.length, e);
      expect(target.length, e);
      expect(result.containsKey(_KeyCounter(e + k - 1)), isTrue);
      expect(result.containsKey(_KeyCounter(0)), isFalse);
    });
  });
}

// --- helper for the #1591 allocation test ---

/// Counts hashCode invocations while returning a STABLE hashCode (id), so the
/// key stays usable in maps. The old per-op rebuild re-hashes every key per op
/// (O(K*E)); the single working copy hashes them once (O(E+K)).
class _KeyCounter {
  final int id;
  _KeyCounter(this.id);
  static int hc = 0;
  @override
  int get hashCode {
    hc++;
    return id.hashCode;
  }

  @override
  bool operator ==(Object other) => other is _KeyCounter && other.id == id;
  @override
  String toString() => '_KeyCounter($id)';
}
