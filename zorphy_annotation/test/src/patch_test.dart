import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// TDD5 (issue #1600) — direct mirrored unit tests for the unmirrored
// `zorphy_annotation` runtime primitives in `lib/src/patch.dart`
// (`PatchValue` and its variants). The primitives were only exercised
// indirectly through codegen tests; these pin the edge contracts directly.

void main() {
  group('PatchValue unset vs explicit null', () {
    // The issue names the absent shape `PatchValue.absent`; the runtime calls
    // it `PatchValue.unchanged()`. The contract is the distinction: "leave the
    // field alone" is not the same as "set it to null" — both can carry a null
    // `valueOrNull`, so `isSet` (not the value) is what tells them apart.
    test('PatchValue.absent vs PatchValue.set(null) distinguishes unset from explicit null', () {
      const unset = PatchValue<String?>.unchanged();
      const explicitNull = PatchValue<String?>.set(null);

      // Unset: not part of the patch, no value, touches no pointer.
      expect(unset.isUnchanged, isTrue);
      expect(unset.isSet, isFalse);
      expect(unset.isDelta, isFalse);
      expect(unset.valueOrNull, isNull);
      expect(unset.changedPaths, isEmpty);

      // Explicit null: a real set, value null, the field itself is the pointer.
      expect(explicitNull.isUnchanged, isFalse);
      expect(explicitNull.isSet, isTrue);
      expect(explicitNull.valueOrNull, isNull); // same null valueOrNull…
      expect(explicitNull.changedPaths, {''}); // …but a different contract

      // The two are never equal: the distinction is carried by the shape, not
      // by valueOrNull (hash codes can collide in theory, so `==` is the
      // discriminator here).
      expect(unset == explicitNull, isFalse);
      expect(explicitNull == unset, isFalse);

      // A non-null set is a third, distinct shape.
      const setA = PatchValue<String?>.set('a');
      expect(setA.isSet, isTrue);
      expect(setA.valueOrNull, 'a');
      expect(setA == explicitNull, isFalse);
      expect(setA == unset, isFalse);
    });
  });

  group('PatchValue equality and hashCode', () {
    // Structural semantics: a set equals another set with the same value,
    // unchanged equals any unchanged, a delta equals a delta with the same
    // inner patch, and hashCode agrees with == in every case.
    test('equality and hashCode match structural semantics', () {
      const unsetA = PatchValue<String>.unchanged();
      const unsetB = PatchValue<String>.unchanged();
      // Non-const instances: two separately-built sets with the same value must
      // still be equal (value semantics), which a const-folded/identical-only
      // comparison would wrongly reject.
      final setA = PatchValue<String>.set('a');
      final setB = PatchValue<String>.set('b');
      final setA2 = PatchValue<String>.set('a');
      final deltaA = PatchValue<List<String>>.delta(
        const ListPatchDelta<String>([]),
      );
      final deltaB = PatchValue<List<String>>.delta(
        const ListPatchDelta<String>([]),
      );

      // Sets: value equality, hash agrees.
      expect(setA == setA2, isTrue);
      expect(setA.hashCode, setA2.hashCode);
      expect(setA == setB, isFalse);
      expect(setA.hashCode == setB.hashCode, isFalse);

      // Unchanged: all unchanged are equal (same runtime shape), hash agrees.
      expect(unsetA == unsetB, isTrue);
      expect(unsetA.hashCode, unsetB.hashCode);

      // A set is never equal to an unchanged.
      expect(setA == unsetA, isFalse);
      expect(unsetA == setA, isFalse);

      // Delta: equality is the inner delta's, hash agrees with it.
      expect(deltaA == deltaB, isTrue);
      expect(deltaA.hashCode, deltaB.hashCode);
      // cross-shape: a delta is not a set (compare through the common
      // base type so the unrelated-type check stays silent)
      final PatchValue<Object?> anyDelta = deltaA;
      final PatchValue<Object?> anySet = setA;
      expect(anyDelta == anySet, isFalse);

      // Symmetric and transitive across the family.
      expect(setA == setA2 && setA2 == setA, isTrue);
      expect(unsetA == unsetB && unsetB == unsetA, isTrue);
    });
  });
}
