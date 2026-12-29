// Paired test for zorphy_annotation/lib/src/patch_values.dart.
//
// Issue #1445:
//   - AC2: composing a non-empty delta onto PatchSet(null) must throw a
//     descriptive StateError instead of applying the delta to null.
//   - AC3: PatchNested.compose must keep the PatchNested wrapper (it used to
//     return the unwrapped inner ZorphyPatch) and composeNested must not
//     perform an unchecked `as SubPatch` cast.
//
// Before the fix these tests fail (RED) for the reasons the issue names.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// The smallest concrete patch: a constant replacement, whose `compose`
/// returns the concrete type so the nested wrapper's type can be preserved.
class _Const implements ZorphyPatch<String> {
  const _Const(this.value);

  final String value;

  @override
  bool get isEmpty => false;

  @override
  bool get isNotEmpty => true;

  @override
  String apply(String target) => value;

  @override
  _Const compose(ZorphyPatch<String> next) => next is _Const ? next : this;

  @override
  _Const invert(String before) => _Const(before);

  @override
  Map<String, Object?> toWire() => {'const': value};

  @override
  Set<String> get changedPaths => const <String>{''};
}

void main() {
  group('AC2 PatchValue.compose over PatchSet(null)', () {
    test(
      'a non-empty delta onto PatchSet(null) throws a descriptive StateError',
      () {
        const setNull = PatchValue<Map<String, int>?>.set(null);
        const delta = PatchValue<Map<String, int>?>.delta(
          MapPatchDelta<String, int>(<MapPatchOp<String, int>>[
            MapPatchOp<String, int>.put('a', 1),
          ]),
        );

        expect(
          () => setNull.compose(delta),
          throwsA(
            isA<StateError>().having(
              (StateError e) => e.message,
              'message',
              contains('null'),
            ),
          ),
        );
      },
    );

    test('an empty delta onto PatchSet(null) is a harmless no-op', () {
      final setNull = PatchValue<Map<String, int>?>.set(null);
      final emptyDelta = PatchValue<Map<String, int>?>.delta(
        MapPatchDelta<String, int>.empty(),
      );

      // Composing the identity delta must not throw and must leave a null set.
      expect(() => setNull.compose(emptyDelta), returnsNormally);
      expect(setNull.compose(emptyDelta).valueOrNull, isNull);
    });

    test('a non-null set folded with a delta still applies the delta', () {
      const set = PatchValue<Map<String, int>>.set({'a': 0});
      const delta = PatchValue<Map<String, int>>.delta(
        MapPatchDelta<String, int>(<MapPatchOp<String, int>>[
          MapPatchOp<String, int>.put('a', 1),
        ]),
      );

      expect(set.compose(delta).valueOrNull, {'a': 1});
    });
  });

  group('AC3 PatchNested.compose keeps the wrapper', () {
    test('compose returns a PatchNested, not the bare inner patch', () {
      const nested = PatchNested<String, _Const>(_Const('a'));
      const other = PatchNested<String, _Const>(_Const('b'));

      final composed = nested.compose(other);

      // compose keeps the wrapper; the inner is widened to ZorphyPatch<Sub>
      // so no unchecked cast is needed (a nested compose need not narrow).
      expect(composed, isA<PatchNested<String, ZorphyPatch<String>>>());
      expect(composed, isA<PatchNested<String, ZorphyPatch<String>>>());
      // The composed value still behaves as a nested patch.
      expect(composed.apply('seed'), 'b');
    });

    test('compose of a bare inner patch still wraps the result', () {
      const nested = PatchNested<String, _Const>(_Const('a'));

      final composed = nested.compose(const _Const('b'));

      expect(composed, isA<PatchNested<String, ZorphyPatch<String>>>());
      expect(composed.apply('seed'), 'b');
    });

    test('composeNested returns a PatchNested with the composed inner', () {
      const nested = PatchNested<String, _Const>(_Const('a'));
      const next = PatchNested<String, _Const>(_Const('b'));

      final composed = nested.composeNested(next);

      expect(composed, isA<PatchNested<String, _Const>>());
      expect(composed.patch, isA<_Const>());
      expect(composed.apply('seed'), 'b');
    });
  });
}
