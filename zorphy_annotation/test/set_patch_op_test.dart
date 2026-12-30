// Tests for the set operation vocabulary (issue #1462): `SetPatchOp` and its
// three variants. Paired with `lib/src/set_patch_op.dart` (repo rule 9).

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('SetPatchOp.apply', () {
    test(
      'replaceAll returns a fresh equal set and leaves the target untouched',
      () {
        final target = <String>{'a', 'b'};
        final result = SetPatchOp<String>.replaceAll(<String>{'c'})
            .apply(target);
        expect(result, <String>{'c'});
        expect(identical(result, target), isFalse);
        expect(target, <String>{'a', 'b'});
      },
    );

    test('add inserts and remove drops, neither mutating the target', () {
      final addTarget = <String>{'a'};
      expect(SetPatchOp<String>.add('b').apply(addTarget), <String>{'a', 'b'});
      expect(addTarget, <String>{'a'});
      final removeTarget = <String>{'a', 'b'};
      expect(SetPatchOp<String>.remove('a').apply(removeTarget), <String>{'b'});
      expect(removeTarget, <String>{'a', 'b'});
    });

    test('remove of an absent element is the identity', () {
      final target = <String>{'a'};
      expect(SetPatchOp<String>.remove('zz').apply(target), target);
    });
  });

  group('SetReplaceAll equality is structural (not identity)', () {
    test('two equal, distinct instances compare equal and hash equal', () {
      final a = SetReplaceAll<String>(<String>{'x', 'y'});
      final b = SetReplaceAll<String>(<String>{'x', 'y'});
      expect(identical(a, b), isFalse);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('different contents are unequal', () {
      final a = SetReplaceAll<String>(<String>{'x'});
      final b = SetReplaceAll<String>(<String>{'x', 'y'});
      expect(a == b, isFalse);
    });

    test(
      'same length but different content is unequal (kills a flipped match)',
      () {
        final a = SetReplaceAll<String>(<String>{'x', 'y'});
        final b = SetReplaceAll<String>(<String>{'x', 'z'});
        expect(a == b, isFalse);
        expect(b == a, isFalse);
      },
    );

    test('a different length is unequal even with overlapping contents', () {
      final a = SetReplaceAll<String>(<String>{'x', 'y'});
      final b = SetReplaceAll<String>(<String>{'x'});
      expect(a == b, isFalse);
      expect(b == a, isFalse);
    });

    test('a different op kind is unequal', () {
      final replace = SetReplaceAll<String>(<String>{'x'});
      final Object add = SetAdd<String>('x');
      expect(replace == add, isFalse);
      expect(add == replace, isFalse);
    });

    test('a non-SetPatchOp is unequal', () {
      final Object plainSet = <String>{'x'};
      expect(SetReplaceAll<String>(<String>{'x'}) == plainSet, isFalse);
      expect(SetReplaceAll<String>(<String>{'x'}) == Object(), isFalse);
    });
  });

  group('SetAdd / SetRemove equality and apply', () {
    test(
      'equal values compare equal; a value is applied additively/removed',
      () {
        expect(SetAdd<String>('a'), SetAdd<String>('a'));
        expect(SetRemove<String>('a'), SetRemove<String>('a'));
        final Object intAdd = SetAdd<int>(1);
        expect(SetAdd<String>('a') == intAdd, isFalse);
        expect(SetAdd<String>('a').apply(<String>{}), <String>{'a'});
        expect(SetRemove<String>('a').apply(<String>{'a', 'b'}), <String>{'b'});
      },
    );
  });

  // Issue #1563 (G16): SetAdd/SetRemove compare carried values by deep
  // equality. Two distinct [1] lists (the issue's literal AC) stand in for
  // wire-round-tripped values.
  group('SetAdd / SetRemove compare values by deep equality (#1563)', () {
    test('SetAdd: two distinct [1] values are equal, hashCode matches', () {
      final a = SetAdd<List<int>>(<int>[1]);
      final b = SetAdd<List<int>>(<int>[1]);
      expect(a == b, isTrue); // was: false — shallow == on the value
      expect(b == a, isTrue);
      expect(a.hashCode, b.hashCode); // was: different — shallow value hash
    });

    test('SetRemove: two distinct [1] values are equal, hashCode matches', () {
      final a = SetRemove<List<int>>(<int>[1]);
      final b = SetRemove<List<int>>(<int>[1]);
      expect(a == b, isTrue);
      expect(a.hashCode, b.hashCode);
    });

    // Review round (PR #1617): a carried cyclic value whose path-sensitive
    // deep hash differs from its depth-shifted twin must not compare equal —
    // `==` and `hashCode` stay consistent on the ops that carry it.
    test('cyclic value: a depth-shifted twin stays unequal', () {
      final cycle = <Object?>[];
      cycle.add(cycle);
      cycle.add(0);
      final copy = List<Object?>.of(cycle);
      final addA = SetAdd<List<Object?>>(cycle);
      final addB = SetAdd<List<Object?>>(copy);
      expect(addA.hashCode, isNot(addB.hashCode));
      expect(addA == addB, isFalse); // was: true with differing hashCode
      expect(addB == addA, isFalse);
      final removeA = SetRemove<List<Object?>>(cycle);
      final removeB = SetRemove<List<Object?>>(copy);
      expect(removeA.hashCode, isNot(removeB.hashCode));
      expect(removeA == removeB, isFalse); // was: true with differing hashCode
      expect(removeB == removeA, isFalse);
      // An isomorphic cycle with the same shape still compares equal.
      final twin = <Object?>[];
      twin.add(twin);
      twin.add(0);
      final addC = SetAdd<List<Object?>>(twin);
      expect(addA == addC, isTrue);
      expect(addA.hashCode, addC.hashCode);
      final removeC = SetRemove<List<Object?>>(twin);
      expect(removeA == removeC, isTrue);
      expect(removeA.hashCode, removeC.hashCode);
    });

    test('negative control: deeply unequal values are not equal', () {
      expect(
        SetAdd<List<int>>(<int>[1]) == SetAdd<List<int>>(<int>[2]),
        isFalse,
      );
      expect(
        SetRemove<List<int>>(<int>[1]) == SetRemove<List<int>>(<int>[2]),
        isFalse,
      );
    });
  });

  // Issue #1562 (G15): SetReplaceAll.operator == omitted the runtimeType guard
  // its siblings SetAdd/SetRemove carry, so SetReplaceAll<num>({1}) ==
  // SetReplaceAll<int>({1}) was asymmetric (true one way, false the other).
  group('SetReplaceAll equality is runtimeType-guarded (issue #1562)', () {
    test(
      'SetReplaceAll<num>({1}) != SetReplaceAll<int>({1}) and reverse (AC1)',
      () {
        final numOp = SetReplaceAll<num>(<num>{1});
        final intOp = SetReplaceAll<int>(<int>{1});
        expect(numOp == intOp, isFalse);
        expect(intOp == numOp, isFalse);
      },
    );

    test('symmetry across subtype type arguments (AC2)', () {
      final pairs = <(SetReplaceAll<Object?>, SetReplaceAll<Object?>)>[
        (SetReplaceAll<num>(<num>{1}), SetReplaceAll<int>(<int>{1})),
        (SetReplaceAll<num>(<num>{1.5}), SetReplaceAll<double>(<double>{1.5})),
        (SetReplaceAll<int>(<int>{1}), SetReplaceAll<double>(<double>{1.0})),
        (SetReplaceAll<Object?>(<Object?>{1}), SetReplaceAll<int>(<int>{1})),
      ];
      for (final (a, b) in pairs) {
        expect(a == b, isFalse, reason: '$a == $b');
        expect(b == a, isFalse, reason: '$b == $a');
      }
    });

    test('same type arguments still compare equal and hash equal (negative control)', () {
      final a = SetReplaceAll<num>(<num>{1});
      final b = SetReplaceAll<num>(<num>{1});
      expect(a == b, isTrue);
      expect(b == a, isTrue);
      expect(a.hashCode, b.hashCode);
    });

    test('same type arguments, different contents, remain unequal (negative control)', () {
      final a = SetReplaceAll<num>(<num>{1});
      final b = SetReplaceAll<num>(<num>{2});
      expect(a == b, isFalse);
      expect(b == a, isFalse);
    });
  });
}
