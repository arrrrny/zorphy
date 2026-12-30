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
}
