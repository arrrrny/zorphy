// Paired test for zorphy_annotation/lib/src/patch_base.dart.
//
// Issue #1445, AC3: `PatchBase.changedPaths` tested
// `nested is PatchBase` instead of `is ZorphyPatch`, so a [PatchNested] that
// wraps a non-PatchBase ZorphyPatch (e.g. a MapPatchDelta/ListPatchDelta or a
// hand-rolled patch) reported only the field path and LOST its leaf pointers.
// Before the fix the first test fails (RED) with just '/payload' instead of
// the expanded '/payload/k1', '/payload/k2'.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum _Field { name, payload, count }

/// A minimal concrete [PatchBase] used to drive [changedPaths] in isolation.
class _TestPatch extends PatchBase<_Field, _Field> {
  _TestPatch(super.patchMap);

  @override
  String wireNameFor(_Field key) => switch (key) {
    _Field.name => 'name',
    _Field.payload => 'payload',
    _Field.count => 'count',
  };

  @override
  bool get isEmpty => patchMap.isEmpty;

  @override
  _Field apply(_Field target) => target;

  @override
  PatchBase<_Field, _Field> compose(PatchBase<_Field, _Field> next) => this;

  @override
  PatchBase<_Field, _Field> invert(_Field before) => this;
}

void main() {
  group('AC3 PatchBase.changedPaths expands a non-PatchBase nested patch', () {
    test('a PatchNested wrapping a MapPatchDelta reports element paths', () {
      // PatchNested<String, MapPatchDelta<String, int>>: the inner patch is a
      // ZorphyPatch but NOT a PatchBase — exactly the case the old
      // `nested is PatchBase` check dropped, losing the leaf pointers.
      final nested = PatchNested<Map<String, int>, MapPatchDelta<String, int>>(
        MapPatchDelta<String, int>(<MapPatchOp<String, int>>[
          MapPatchOp<String, int>.put('k1', 1),
          MapPatchOp<String, int>.put('k2', 2),
        ]),
      );
      final patch = _TestPatch(<_Field, Object?>{_Field.payload: nested});

      expect(patch.changedPaths, {'/payload/k1', '/payload/k2'});
    });

    test('a PatchNested wrapping a ListPatchDelta reports index paths', () {
      final nested = PatchNested<List<int>, ListPatchDelta<int>>(
        ListPatchDelta<int>(<ListPatchOp<int>>[
          ListPatchOp<int>.updateAt(0, 7),
          ListPatchOp<int>.updateAt(1, 8),
        ]),
      );
      final patch = _TestPatch(<_Field, Object?>{_Field.payload: nested});

      expect(patch.changedPaths, contains('/payload/0'));
      expect(patch.changedPaths, contains('/payload/1'));
    });

    test('a plain (non-nested) field still reports just the field path', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.name: const _Plain('x'),
      });

      expect(patch.changedPaths, {'/name'});
    });

    test('a whole-value map delta on a plain field reports the field', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.count: MapPatchDelta<String, int>(<MapPatchOp<String, int>>[
          MapPatchOp<String, int>.put('a', 1),
        ]),
      });

      expect(patch.changedPaths, {'/count/a'});
    });
  });

  group('3c (additional evidence item) a Function has no wire form', () {
    test('toWire refuses a Function value instead of invoking it', () {
      final patch = _TestPatch(<_Field, Object?>{_Field.count: () => 42});

      expect(() => patch.toWire(), throwsArgumentError);
    });

    test('a non-function value still encodes normally (control)', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.name: 'x',
        _Field.count: 3,
      });

      expect(patch.toWire(), {'name': 'x', 'count': 3});
    });
  });

  group('4a cycle and depth guards on the patch wire (#1550)', () {
    /// A list nested [depth] levels deep, ending in a scalar.
    Object? nested(int depth) =>
        depth == 0 ? <Object?>[0] : <Object?>[nested(depth - 1)];

    test(
      'a self-referential list throws ArgumentError, not StackOverflowError',
      () {
        final list = <Object?>[];
        list.add(list);
        final patch = _TestPatch(<_Field, Object?>{_Field.payload: list});
        expect(
          () => patch.toWire(),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              contains('cyclic'),
            ),
          ),
        );
      },
    );

    test('a self-referential map throws ArgumentError', () {
      final map = <String, Object?>{};
      map['self'] = map;
      final patch = _TestPatch(<_Field, Object?>{_Field.payload: map});
      expect(
        () => patch.toWire(),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('cyclic'),
          ),
        ),
      );
    });

    test('a mutual list<->map cycle throws ArgumentError', () {
      final list = <Object?>[];
      final map = <String, Object?>{'l': list};
      list.add(map);
      final patch = _TestPatch(<_Field, Object?>{_Field.payload: list});
      expect(() => patch.toWire(), throwsA(isA<ArgumentError>()));
    });

    test('a shared subtree is not a cycle and still encodes', () {
      final shared = <Object?>[1, 2];
      final patch = _TestPatch(<_Field, Object?>{
        _Field.payload: <String, Object?>{'a': shared, 'b': shared},
      });
      expect(patch.toWire(), {
        'payload': {
          'a': [1, 2],
          'b': [1, 2],
        },
      });
    });

    test('a payload deeper than zorphyWireMaxDepth throws ArgumentError', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.payload: nested(zorphyWireMaxDepth + 1),
      });
      expect(
        () => patch.toWire(),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('maxDepth'),
          ),
        ),
      );
    });

    test('nesting at the accepted bound encodes (pins depth > vs >=)', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.payload: nested(zorphyWireMaxDepth),
      });
      expect(() => patch.toWire(), returnsNormally);
    });

    test('a shallow payload still encodes (control)', () {
      final patch = _TestPatch(<_Field, Object?>{
        _Field.payload: <Object?>[1, 2, 3],
      });
      expect(patch.toWire(), {
        'payload': [1, 2, 3],
      });
    });
  });
}

/// A minimal leaf value the patch map can carry (not a patch/delta).
class _Plain {
  const _Plain(this.value);
  final String value;
}
