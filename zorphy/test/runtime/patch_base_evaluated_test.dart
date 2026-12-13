import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('PatchBase construction and state', () {
    test('default constructor creates a fresh mutable map per instance', () {
      final first = _TestPatch();
      final second = _TestPatch();
      expect(identical(first.patchMap, second.patchMap), isFalse);
      first.patchMap[_Field.age] = 1;
      expect(second.patchMap, isEmpty);
    });

    test('provided map is retained by identity', () {
      final map = <_Field, dynamic>{_Field.age: 1};
      final patch = _TestPatch(map);
      expect(patch.patchMap, same(map));
    });

    test('const empty is immutable and has inverse emptiness state', () {
      const patch = _TestPatch.empty();
      expect(patch.patchMap, isEmpty);
      expect(patch.isEmpty, isTrue);
      expect(patch.isNotEmpty, isFalse);
      expect(
        () => patch.patchMap[_Field.age] = 1,
        throwsA(anyOf(isA<UnsupportedError>(), isA<TypeError>())),
      );
      expect(_TestPatch({_Field.age: 1}).isNotEmpty, isTrue);
    });
  });

  group('PatchBase changedPaths', () {
    test('empty and raw values address their wire field', () {
      expect(const _TestPatch.empty().changedPaths, isEmpty);
      expect(_TestPatch({_Field.age: 1}).changedPaths, {'/age'});
      expect(_TestPatch({_Field.name_: 'value'}).changedPaths, {'/name'});
    });

    test('nested empty patch addresses the parent field', () {
      final patch = _TestPatch({
        _Field.address: const PatchNested<_Entity, _TestPatch>(
          _TestPatch.empty(),
        ),
      });
      expect(patch.changedPaths, {'/address'});
    });

    test('nested leaves are prefixed and sibling paths are distinct', () {
      final patch = _TestPatch({
        _Field.address: PatchNested<_Entity, _TestPatch>(
          _TestPatch({_Field.name_: 'street', _Field.age: 2}),
        ),
      });
      expect(patch.changedPaths, {'/address/name', '/address/age'});
    });

    test('raw nested values address only the parent', () {
      final patch = _TestPatch({_Field.address: const _Entity(1)});
      expect(patch.changedPaths, {'/address'});
    });
  });

  group('PatchBase conflictingPaths', () {
    test('identical paths conflict at the shared pointer', () {
      final first = _TestPatch({_Field.age: 1});
      final second = _TestPatch({_Field.age: 2});
      expect(first.conflictingPaths(second), {'/age'});
    });

    test('ancestor replacements conflict in both directions', () {
      final parent = _TestPatch({_Field.address: const _Entity(1)});
      final child = _TestPatch({
        _Field.address: PatchNested<_Entity, _TestPatch>(
          _TestPatch({_Field.name_: 'street'}),
        ),
      });
      expect(parent.conflictingPaths(child), {'/address'});
      expect(child.conflictingPaths(parent), {'/address'});
    });

    test('sibling leaves and token-prefix lookalikes stay disjoint', () {
      final first = _TestPatch({
        _Field.address: PatchNested<_Entity, _TestPatch>(
          _TestPatch({_Field.name_: 'street'}),
        ),
      });
      final second = _TestPatch({
        _Field.address: PatchNested<_Entity, _TestPatch>(
          _TestPatch({_Field.age: 2}),
        ),
      });
      expect(first.conflictingPaths(second), isEmpty);
      expect(
        _TestPatch({_Field.name_: 'a'})
            .conflictingPaths(_TestPatch({_Field.age: 1})),
        isEmpty,
      );
    });

    test('empty patches have no conflicts', () {
      expect(
        const _TestPatch.empty().conflictingPaths(_TestPatch({_Field.age: 1})),
        isEmpty,
      );
    });
  });

  group('PatchBase composition and copies', () {
    test(
      'composePatches delegates to compose with left-to-right overwrite',
      () {
        final first = _TestPatch({_Field.age: 1, _Field.name_: 'first'});
        final second = _TestPatch({_Field.age: 2});
        final composed = first.composePatches(second) as _TestPatch;
        expect(composed.patchMap, {_Field.age: 2, _Field.name_: 'first'});
      },
    );

    test('toPatch returns an independent mutable copy', () {
      final patch = _TestPatch({_Field.age: 1});
      final copy = patch.toPatch();
      expect(copy, patch.patchMap);
      expect(identical(copy, patch.patchMap), isFalse);
      copy[_Field.age] = 2;
      expect(patch.patchMap[_Field.age], 1);
    });
  });

  group('PatchBase toWire conversion', () {
    test('omits null raw values', () {
      final patch = _TestPatch({_Field.name_: null, _Field.age: 7});
      expect(patch.toWire(), {'age': 7});
    });

    test('converts dates, enums, lists, maps, and primitives', () {
      final patch = _TestPatch({
        _Field.name_: DateTime.utc(2026, 1, 2, 3, 4, 5),
        _Field.age: _Color.blue,
        _Field.address: [
          1,
          true,
          'text',
          {'when': DateTime.utc(2026, 2, 3)},
        ],
        _Field.other: 2.5,
      });
      expect(patch.toWire(), {
        'name': '2026-01-02T03:04:05.000Z',
        'age': 'blue',
        'address': [
          1,
          true,
          'text',
          {'when': '2026-02-03T00:00:00.000Z'},
        ],
        'other': 2.5,
      });
    });

    test('round-trips a local DateTime without changing its offset', () {
      final local = DateTime(2026, 1, 2, 3, 4, 5);
      final wire = _TestPatch({_Field.name_: local}).toWire();
      expect(wire, {'name': local.toIso8601String()});
      // `DateTime.parse` reads a string with no `Z` back as the same local
      // instant, and `DateTime.==` compares `isUtc` too, so a UTC normalisation
      // would make this fail.
      expect(DateTime.parse(wire['name']! as String), local);
    });

    test('converts Uri and BigInt to their string form', () {
      final patch = _TestPatch({
        _Field.name_: Uri.parse('https://example.com/a?b=1'),
        _Field.age: BigInt.from(42),
      });
      expect(patch.toWire(), {
        'name': 'https://example.com/a?b=1',
        'age': '42',
      });
    });

    test('encodes a polymorphic model through its own toWire', () {
      final patch = _TestPatch({_Field.address: const _WireModel()});
      expect(patch.toWire(), {
        'address': {'kind': 'model'},
      });
    });

    test('encodes a nested PatchBase through its own toWire', () {
      final patch = _TestPatch({
        _Field.address: _TestPatch({_Field.name_: 'street'}),
      });
      expect(patch.toWire(), {
        'address': {'name': 'street'},
      });
    });

    test('encodes a collection delta through its own wire form', () {
      final patch = _TestPatch({
        _Field.address: ListPatchDelta<int>([ListPatchOp<int>.append(1)]),
        _Field.other: MapPatchDelta<String, int>([
          MapPatchOp<String, int>.put('k', 2),
        ]),
      });
      expect(patch.toWire(), {
        'address': {
          'ops': [
            {'op': 'append', 'item': 1},
          ],
        },
        'other': {
          'ops': [
            {'op': 'put', 'key': 'k', 'value': 2},
          ],
        },
      });
    });

    test('invokes a Function value and encodes its result', () {
      expect(_TestPatch({_Field.name_: () => 'lazy'}).toWire(), {
        'name': 'lazy',
      });
    });

    test('stringifies non-String map keys', () {
      expect(
        _TestPatch({
          _Field.address: {1: 'a'},
        }).toWire(),
        {
          'address': {'1': 'a'},
        },
      );
    });

    test('encodes a non-List iterable as a fixed-length List', () {
      final encoded = _TestPatch({
        _Field.address: {1, 2},
      }).toWire();
      expect(encoded, {
        'address': [1, 2],
      });
      expect((encoded['address'] as List), [1, 2]);
      expect(() => (encoded['address'] as List).add(3), throwsUnsupportedError);
    });

    test('recursively encodes a String-keyed map', () {
      final patch = _TestPatch({
        _Field.address: {
          'when': DateTime.utc(2026, 2, 3),
          'nested': {'color': _Color.blue},
        },
      });
      expect(patch.toWire(), {
        'address': {
          'when': '2026-02-03T00:00:00.000Z',
          'nested': {'color': 'blue'},
        },
      });
    });

    test('rejects a non-finite double', () {
      for (final value in [double.nan, double.infinity, -double.infinity]) {
        expect(
          () => _TestPatch({_Field.other: value}).toWire(),
          throwsA(
            isA<ArgumentError>()
                // The message is what tells a consumer WHY the value has no
                // wire form; a `NaN` that CAN be encoded would round-trip as
                // `null` on the receiving side, so the diagnostic is the whole
                // safety story. Pin it, not just the type.
                .having(
                  (error) => error.message,
                  'message',
                  'a non-finite double has no wire form',
                )
                .having((error) => error.name, 'name', 'value'),
          ),
          reason: '$value has no wire form',
        );
      }
    });

    test('rejects an unsupported wire type', () {
      expect(
        () => _TestPatch({_Field.address: Object()}).toWire(),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  test('test patch apply and invert satisfy the base contract', () {
    const original = _Entity(3);
    final patch = _TestPatch({_Field.age: 7});
    expect(patch.apply(original), const _Entity(7));
    expect(patch.applyTo(original), const _Entity(7));
    expect(patch.invert(original).apply(patch.apply(original)), original);
    expect(const _TestPatch.empty().apply(original), same(original));
    expect(patch.toWire(), {'age': 7});
  });
}

enum _Field { name_, age, address, other }

final class _Entity {
  final int value;

  const _Entity(this.value);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _Entity && other.value == value;

  @override
  int get hashCode => value.hashCode;
}

final class _TestPatch extends PatchBase<_Entity, _Field> {
  _TestPatch([Map<_Field, dynamic>? patchMap]) : super(patchMap);
  const _TestPatch.empty() : super.empty();

  @override
  bool get isEmpty => patchMap.isEmpty;

  @override
  String wireNameFor(_Field key) => key == _Field.name_ ? 'name' : key.name;

  @override
  _Entity apply(_Entity target) {
    if (isEmpty) return target;
    return _Entity(patchMap[_Field.age] as int? ?? target.value);
  }

  @override
  _Entity applyTo(_Entity entity) => apply(entity);

  @override
  _TestPatch compose(covariant _TestPatch next) =>
      _TestPatch({...patchMap, ...next.patchMap});

  @override
  _TestPatch invert(_Entity before) => _TestPatch({_Field.age: before.value});
}

enum _Color { blue }

// A generated polymorphic model implements its family marker AND the wire
// capability: `ZorphyPolymorphicBase` is deliberately memberless (issue
// #1041), so `toWire` comes from `ZorphyBoundedWireEncodable`. Declaring only
// the marker made this double fall through to the encoder's
// `Unsupported wire value type` arm.
final class _WireModel
    implements ZorphyPolymorphicBase, ZorphyBoundedWireEncodable {
  const _WireModel();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {
    'kind': 'model',
  };
}
