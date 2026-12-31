import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// TDD5 (issue #1600) — direct mirrored unit tests for the unmirrored
// `zorphy_annotation` runtime primitives in `lib/src/map_patch_op.dart`
// (`MapPatchOp` and its put/remove/replaceAll variants) and
// `lib/src/map_patch_delta.dart` (the composed delta over those ops). They
// were only exercised indirectly through codegen tests; these pin the edge
// contracts directly.

void main() {
  group('map patch ops on empty and populated maps', () {
    // put / remove / replaceAll apply to an empty map and a populated map,
    // never mutate their target, and a remove of an absent key is a no-op.
    test('put, remove, and nested patch ops compose deterministically on empty and populated maps', () {
      final empty = <String, int>{};
      final populated = {'a': 1, 'b': 2, 'c': 3};

      // --- put: inserts when absent, overwrites when present, target untouched ---
      final putB = MapPatchOp<String, int>.put('b', 20);
      expect(putB.apply(empty), {'b': 20});
      expect(putB.apply(populated), {'a': 1, 'b': 20, 'c': 3});
      expect(populated, {'a': 1, 'b': 2, 'c': 3}); // not mutated

      final putNew = MapPatchOp<String, int>.put('z', 26);
      expect(putNew.apply(populated), {'a': 1, 'b': 2, 'c': 3, 'z': 26});

      // --- remove: removes when present, no-op when absent, target untouched ---
      final removeA = MapPatchOp<String, int>.remove('a');
      expect(removeA.apply(populated), {'b': 2, 'c': 3});
      expect(
        removeA.apply(empty),
        isEmpty,
      ); // absent key: no-op, empty stays empty
      expect(populated, {'a': 1, 'b': 2, 'c': 3}); // not mutated

      // --- replaceAll: replaces the whole map, target untouched ---
      final replace = MapPatchOp<String, int>.replaceAll({'x': 9});
      expect(replace.apply(populated), {'x': 9});
      expect(replace.apply(empty), {'x': 9});

      // --- nested patch ops compose deterministically ---
      // A map field's operational patch is a delta of ops (put/remove/replaceAll)
      // applied in order. Composing two deltas and applying == applying them
      // sequentially, on empty and populated maps alike, and repeated application
      // to a fresh copy is identical (deterministic, no hidden state).
      final d1 = MapPatchDelta<String, int>([
        MapPatchOp<String, int>.put('a', 100),
        MapPatchOp<String, int>.remove('c'),
      ]);
      final d2 = MapPatchDelta<String, int>([
        MapPatchOp<String, int>.put('b', 200),
        MapPatchOp<String, int>.put('d', 4),
      ]);

      final composed = d1.compose(d2);
      // composition == sequential application, populated and empty
      expect(composed.apply(populated), d1.apply(d2.apply(populated)));
      expect(composed.apply(empty), d1.apply(d2.apply(empty)));
      // determinism: same delta, fresh copies, identical result
      expect(
        composed.apply(Map<String, int>.of(populated)),
        composed.apply(populated),
      );
      expect(
        d1.apply(d2.apply(Map<String, int>.of(populated))),
        composed.apply(populated),
      );
      // populated end-to-end: a100, b200, c removed, d added
      expect(composed.apply(populated), {'a': 100, 'b': 200, 'd': 4});

      // a replaceAll inside a delta then a put: the put lands on the replaced map
      final d3 = MapPatchDelta<String, int>([
        MapPatchOp<String, int>.replaceAll({'z': 1}),
        MapPatchOp<String, int>.put('z', 2),
      ]);
      expect(d3.apply(populated), {'z': 2});

      // the empty delta is the identity and composes as such
      final emptyDelta = MapPatchDelta<String, int>.empty();
      expect(emptyDelta.apply(populated), populated);
      expect(emptyDelta.apply(empty), isEmpty);
      expect(emptyDelta.compose(d1).apply(populated), d1.apply(populated));
      expect(d1.compose(emptyDelta).apply(populated), d1.apply(populated));
      // a delta that is a no-op on a map (remove of an absent key) leaves it equal
      expect(
        MapPatchDelta<String, int>([MapPatchOp<String, int>.remove('missing')])
            .apply(populated),
        populated,
      );
    });
  });
}
