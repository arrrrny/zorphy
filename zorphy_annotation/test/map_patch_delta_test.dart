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
}
