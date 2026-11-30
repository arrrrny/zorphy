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
        _TestPatch({
          _Field.name_: 'a',
        }).conflictingPaths(_TestPatch({_Field.age: 1})),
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

  group('PatchBase toJson conversion', () {
    test(
      'omits null raw values but invokes functions and keeps null results',
      () {
        final patch = _TestPatch({
          _Field.name_: null,
          _Field.age: () => 7,
          _Field.address: () => null,
        });
        expect(patch.toJson(), {'age': 7, 'address': null});
      },
    );

    test('converts dates, enums, lists, maps, and primitives', () {
      final patch = _TestPatch({
        _Field.name_: DateTime.utc(2026, 1, 2, 3, 4, 5),
        _Field.age: _Color.blue,
        _Field.address: [
          1,
          true,
          'text',
          {2: DateTime.utc(2026, 2, 3)},
        ],
        _Field.other: 2.5,
      });
      expect(patch.toJson(), {
        'name': '2026-01-02T03:04:05.000Z',
        'age': 'blue',
        'address': [
          1,
          true,
          'text',
          {'2': '2026-02-03T00:00:00.000Z'},
        ],
        'other': 2.5,
      });
    });

    test('prefers toJsonLean and falls back to toJson', () {
      final patch = _TestPatch({
        _Field.name_: _LeanJson(),
        _Field.other: _PlainJson(),
        _Field.address: _ThrowingLeanJson(),
      });
      expect(patch.toJson(), {
        'name': {'lean': true},
        'other': {'plain': true},
        'address': {'fallback': true},
      });
    });

    test('uses toString when JSON methods throw or are absent', () {
      final patch = _TestPatch({
        _Field.name_: _ThrowingJson(),
        _Field.age: _NoJson(),
      });
      expect(patch.toJson(), {'name': 'throwing-json', 'age': 'no-json'});
    });
  });

  test('test patch apply and invert satisfy the base contract', () {
    const original = _Entity(3);
    final patch = _TestPatch({_Field.age: 7});
    expect(patch.apply(original), const _Entity(7));
    expect(patch.applyTo(original), const _Entity(7));
    expect(patch.invert(original).apply(patch.apply(original)), original);
    expect(const _TestPatch.empty().apply(original), same(original));
    expect(patch.toWire(), patch.toJson());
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

  @override
  Map<String, Object?> toWire() => toJson();
}

enum _Color { blue }

final class _LeanJson {
  Map<String, Object?> toJsonLean() => {'lean': true};
  Map<String, Object?> toJson() => {'plain': true};
}

final class _PlainJson {
  Map<String, Object?> toJson() => {'plain': true};
}

final class _ThrowingLeanJson {
  Map<String, Object?> toJsonLean() => throw StateError('lean');
  Map<String, Object?> toJson() => {'fallback': true};
}

final class _ThrowingJson {
  Map<String, Object?> toJsonLean() => throw StateError('lean');
  Map<String, Object?> toJson() => throw StateError('json');
  @override
  String toString() => 'throwing-json';
}

final class _NoJson {
  @override
  String toString() => 'no-json';
}
