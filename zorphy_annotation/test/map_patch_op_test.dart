// Tests for the map operation vocabulary (issue #1563): MapPut compares its
// value by deep equality. Paired with lib/src/map_patch_op.dart (repo rule 9).
// The mirrored pair did not exist before this PR.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  // Issue #1563 (G16): MapPut carries a value that may be a nested collection;
  // two distinct instances with equal contents must compare equal with matching
  // hashCode (the shape a wire round trip produces).
  group('MapPut compares values by deep equality (#1563)', () {
    test('two distinct [1] values are equal, hashCode matches', () {
      final a = MapPut<String, List<int>>('k', <int>[1]);
      final b = MapPut<String, List<int>>('k', <int>[1]);
      expect(a == b, isTrue); // was: false — shallow == on the value
      expect(b == a, isTrue);
      expect(a.hashCode, b.hashCode); // was: different — shallow value hash
    });

    test('nested depth: value is a map holding a list', () {
      final a = MapPut<String, Map<String, Object?>>('k', <String, Object?>{
        'inner': <int>[1],
      });
      final b = MapPut<String, Map<String, Object?>>('k', <String, Object?>{
        'inner': <int>[1],
      });
      expect(a == b, isTrue);
      expect(a.hashCode, b.hashCode);
    });

    // Review round (PR #1617): a carried cyclic value whose path-sensitive
    // deep hash differs from its depth-shifted twin must not compare equal —
    // `==` and `hashCode` stay consistent on the op that carries it.
    test('cyclic value: a depth-shifted twin stays unequal', () {
      final cycle = <Object?>[];
      cycle.add(cycle);
      cycle.add(0);
      final copy = List<Object?>.of(cycle);
      final a = MapPut<String, List<Object?>>('k', cycle);
      final b = MapPut<String, List<Object?>>('k', copy);
      expect(a.hashCode, isNot(b.hashCode));
      expect(a == b, isFalse); // was: true with differing hashCode
      expect(b == a, isFalse);
      // An isomorphic cycle with the same shape still compares equal.
      final twin = <Object?>[];
      twin.add(twin);
      twin.add(0);
      final c = MapPut<String, List<Object?>>('k', twin);
      expect(a == c, isTrue);
      expect(a.hashCode, c.hashCode);
    });

    test('negative control: deeply unequal values or keys are not equal', () {
      expect(
        MapPut<String, List<int>>('k', <int>[1]) ==
            MapPut<String, List<int>>('k', <int>[2]),
        isFalse,
      );
      expect(
        MapPut<String, List<int>>('k', <int>[1]) ==
            MapPut<String, List<int>>('j', <int>[1]),
        isFalse,
      );
    });
  });
}
