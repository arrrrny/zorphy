// Survivor kills for the element-level list ops (#846).
//
// `mutation_gate_shards (5)` and `(0)` measured four undetected mutants:
//   zorphy_annotation/lib/src/patch.dart       Line486_builtin.op.eq_0
//   zorphy_annotation/lib/src/patch.dart       Line488_builtin.op.eq_0
//   zorphy_annotation/lib/src/patch.dart       Line459_builtin.function.arg3_1
//   zorphy_annotation/lib/src/patch_wire.dart  Line453_builtin.arith.add_0
//
// Each one is an arm the existing fixtures could not distinguish:
// `runtimeType` was only ever compared against itself, a removal was only ever
// compared with a different INDEX, and both bound tests on the wire took the
// in-range branch, so the `+ 1` an append must perform was never observed.
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ListRemove value equality (patch.dart)', () {
    test('a covariant type argument makes the runtime types unequal', () {
      // `ListRemove<int>` IS a `ListRemove<num>`, so the `is` check alone would
      // call these equal; the runtimeType comparison is what separates them.
      expect(
        ListRemove<num>(1) == ListRemove<int>(1),
        isFalse,
        reason: 'ListRemove<num> and ListRemove<int> are different collections',
      );
      expect(ListRemove<num>(1), isNot(ListRemove<int>(1)));
      // Same type, same index: equal, which is what makes the case above a
      // statement about the type and not about identity.
      expect(ListRemove<int>(1), ListRemove<int>(1));
    });

    test('same index, different key is not a match', () {
      expect(
        ListRemove<int>(1, key: 'a') == ListRemove<int>(1, key: 'b'),
        isFalse,
      );
      expect(ListRemove<int>(1, key: 'a'), isNot(ListRemove<int>(1, key: 'b')));
      expect(ListRemove<int>(1, key: 'a'), ListRemove<int>(1, key: 'a'));
      // A keyed removal is not an unkeyed one either.
      expect(ListRemove<int>(1), isNot(ListRemove<int>(1, key: 'a')));
    });
  });

  group('ListUpsert hashCode (patch.dart)', () {
    test('index, key and value each reach the hash', () {
      final base = ListUpsert<int>(0, 1, key: 'k');
      expect(
        base.hashCode,
        isNot(ListUpsert<int>(1, 1, key: 'k').hashCode),
        reason: 'a different index is a different operation',
      );
      expect(
        base.hashCode,
        isNot(ListUpsert<int>(0, 2, key: 'k').hashCode),
        reason: 'a different value is a different operation',
      );
      expect(
        base.hashCode,
        isNot(ListUpsert<int>(0, 1, key: 'j').hashCode),
        reason: 'a different key is a different operation',
      );
      // The arguments are hashed in a FIXED order. A permutation of
      // index/key/value is invisible to the assertions above (both sides of a
      // comparison are permuted together), so the composition itself is
      // pinned: `Object.hash` is deterministic for these inputs.
      expect(
        base.hashCode,
        Object.hash(0, 'k', 1),
        reason: 'index, key, value are hashed in that order',
      );
      // Equal operations hash equally, so the three assertions above are about
      // the arguments rather than about hash instability.
      expect(base.hashCode, ListUpsert<int>(0, 1, key: 'k').hashCode);
    });
  });

  group('listDelta known length (patch_wire.dart)', () {
    test('an appending upsert grows the bound a later index is checked against', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<int>(
        const {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [1, 2],
            },
            {'op': 'upsert', 'index': 2, 'key': 3, 'value': 3},
            {'op': 'removeAt', 'index': 2},
          ],
        },
        '/values',
        violations,
        _decodeInt,
      );

      // replaceAll gives length 2; the upsert APPENDS, so the bound every later
      // step is checked against becomes 3 and `removeAt 2` is in range. A bound
      // that shrank would refuse a delta that applies cleanly.
      expect(violations, isEmpty);
      expect(decoded, isNotNull);
      expect(decoded!.apply(const <int>[1, 2]), const <int>[1, 2]);
    });
  });
}

/// The element codec for a `List<int>` wire payload.
int? _decodeInt(Object? raw, String path, List<FieldViolation> violations) {
  if (raw is int) return raw;
  violations.add(FieldViolation(path: path, expected: 'int', actual: ''));
  return null;
}
