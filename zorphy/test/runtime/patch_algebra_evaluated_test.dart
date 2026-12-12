// Pins the legacy `Patch` entry point on purpose until 3.9.0 removes it.
// ignore_for_file: deprecated_member_use
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  test('Patch.fromJson remains an explicit generated-class hook', () {
    expect(
      () => Patch.fromJson<int>(const {'value': 1}),
      throwsA(
        isA<UnimplementedError>().having(
          (error) => error.message,
          'message',
          'fromJson must be implemented by generated Patch classes',
        ),
      ),
    );
  });

  group('ZorphyPatchAlgebra', () {
    test(
      'changedPaths, conflicts, and composePatches use the wire contract',
      () {
        const first = _ValuePatch(1);
        const second = _ValuePatch(2);
        expect(first.changedPaths, {'/value'});
        expect(second.changedPaths, {'/value'});
        expect(first.conflictingPaths(second), {'/value'});
        expect(first.conflictingPaths(const _ValuePatch(null)), isEmpty);
        expect(first.composePatches(second).apply(0), 2);
      },
    );
  });

  group('PatchValue details', () {
    test('unchanged equality, hash, string, and fold are exact', () {
      const value = PatchUnchanged<int>();
      var calls = 0;
      expect(value, const PatchUnchanged<int>());
      expect(value.hashCode, const PatchUnchanged<int>().hashCode);
      expect(value.toString(), 'PatchValue<int>.unchanged()');
      final widerUnchanged = const PatchUnchanged<num>();
      expect(value == widerUnchanged, isFalse);
      expect(widerUnchanged == value, isFalse);
      expect(value, isNot(Object()));
      expect(
        value.fold<int>(() {
          calls++;
          return 1;
        }, (_) => 2),
        1,
      );
      expect(calls, 1);
    });

    test('set equality, hash, string, and fold are exact', () {
      const value = PatchSet<int>(7);
      var calls = 0;
      expect(value, const PatchSet<int>(7));
      expect(value.hashCode, 7.hashCode);
      expect(value.toString(), 'PatchValue<int>.set(7)');
      expect(value, isNot(const PatchSet<int>(8)));
      final widerSet = const PatchSet<num>(7);
      expect(value == widerSet, isFalse);
      expect(widerSet == value, isFalse);
      expect(value, isNot(Object()));
      expect(
        value.fold<int>(() => -1, (v) {
          calls++;
          return v * 2;
        }),
        14,
      );
      expect(calls, 1);
    });
  });

  group('identity guards compare distinct-but-equal instances', () {
    // Every other equality test in this file compares `const` instances, which
    // canonicalise — so `identical(this, other)` short-circuits them and the
    // guard's `||` -> `&&` mutant survives. Two separate allocations of the
    // same value pin the guard from the other side.
    test('PatchUnchanged: two allocations of the same type are equal', () {
      final first = PatchUnchanged<int>();
      final second = PatchUnchanged<int>();
      expect(identical(first, second), isFalse);
      expect(first, second);
      expect(second, first);
      expect(first.hashCode, second.hashCode);
    });

    test('PatchSet: two allocations of the same value are equal', () {
      final first = PatchSet<int>(7);
      final second = PatchSet<int>(7);
      expect(identical(first, second), isFalse);
      expect(first, second);
      expect(second, first);
    });

    test('PatchNested: two allocations around equal patches are equal', () {
      final first = PatchNested<String, _StringPatch>(const _StringPatch('x'));
      final second = PatchNested<String, _StringPatch>(const _StringPatch('x'));
      expect(identical(first, second), isFalse);
      expect(first, second);
      expect(second, first);
    });

    test('MapReplaceAll: two allocations of equal entries are equal', () {
      final first = MapReplaceAll<String, int>({'a': 1});
      final second = MapReplaceAll<String, int>({'a': 1});
      expect(identical(first, second), isFalse);
      expect(first, second);
      expect(second, first);
    });
  });

  group('PatchNested details', () {
    test('delegates state, application, inversion, wire, hash, and string', () {
      const nested = PatchNested<String, _StringPatch>(_StringPatch('next'));
      expect(nested.isEmpty, isFalse);
      expect(nested.isNotEmpty, isTrue);
      expect(nested.apply('before'), 'next');
      expect(nested.applyTo('before'), 'next');
      expect(nested.invert('before').apply('next'), 'before');
      expect(nested.toWire(), {'value': 'next'});
      expect(nested.hashCode, const _StringPatch('next').hashCode);
      expect(
        nested.toString(),
        "PatchNested<String, _StringPatch>(PatchValue<String>.set(next))",
      );
    });

    test('compose and composeNested preserve narrowed delegate types', () {
      const first = PatchNested<String, _StringPatch>(_StringPatch('first'));
      const second = PatchNested<String, _StringPatch>(_StringPatch('second'));
      expect(first.compose(second).apply('before'), 'second');
      expect(
        first.compose(const _StringPatch('plain')).apply('before'),
        'plain',
      );
      final composed = first.composeNested(second);
      expect(composed.patch, const _StringPatch('second'));
      expect(composed.apply('before'), 'second');
    });

    test('invertNested preserves the wrapper and empty state', () {
      const nested = PatchNested<String, _StringPatch>(_StringPatch('next'));
      final inverse = nested.invertNested('before');
      expect(inverse.patch.apply('next'), 'before');
      expect(inverse.apply('next'), 'before');
      const empty = PatchNested<String, _StringPatch>(_StringPatch.empty());
      expect(empty.isEmpty, isTrue);
      expect(empty.isNotEmpty, isFalse);
      expect(empty.apply('same'), same('same'));
    });

    test('equality includes wrapper type and nested value', () {
      const first = PatchNested<String, _StringPatch>(_StringPatch('same'));
      const second = PatchNested<String, _StringPatch>(_StringPatch('same'));
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(
        first,
        isNot(const PatchNested<String, _StringPatch>(_StringPatch('other'))),
      );
      expect(first, isNot(Object()));
      final wider = PatchNested<String, ZorphyPatch<String>>(
        const _StringPatch('same'),
      );
      expect(first == wider, isFalse);
      expect(wider == first, isFalse);
    });
  });

  group('ListPatchOp details', () {
    test('replaceAll copies, hashes, and stringifies exactly', () {
      const op = ListPatchOp<int>.replaceAll([1, 2]);
      final result = op.apply([9]);
      expect(result, [1, 2]);
      expect(identical(result, const [1, 2]), isFalse);
      expect(op.hashCode, Object.hashAll(const [1, 2]));
      expect(op.toString(), 'ListPatchOp<int>.replaceAll([1, 2])');
    });

    test('append, removeAt, and updateAt hash and stringify exactly', () {
      const append = ListPatchOp<int>.append(7);
      const remove = ListPatchOp<int>.removeAt(2);
      const update = ListPatchOp<int>.updateAt(1, 9);
      expect(append.apply([1, 2]), [1, 2, 7]);
      expect(remove.apply([1, 2, 3]), [1, 2]);
      expect(update.apply([1, 2]), [1, 9]);
      expect(append.hashCode, 7.hashCode);
      expect(append.toString(), 'ListPatchOp<int>.append(7)');
      expect(remove.hashCode, 2.hashCode);
      expect(remove.toString(), 'ListPatchOp<int>.removeAt(2)');
      expect(update.hashCode, Object.hash(1, 9));
      expect(update.toString(), 'ListPatchOp<int>.updateAt(1, 9)');
    });

    test('equality distinguishes every payload and generic type', () {
      expect(const ListReplaceAll<int>([1]), const ListReplaceAll<int>([1]));
      expect(
        const ListReplaceAll<int>([1]),
        isNot(const ListReplaceAll<int>([2])),
      );
      expect(const ListAppend<int>(1), isNot(const ListAppend<int>(2)));
      expect(const ListRemoveAt<int>(1), isNot(const ListRemoveAt<int>(2)));
      expect(
        const ListUpdateAt<int>(1, 2),
        isNot(const ListUpdateAt<int>(1, 3)),
      );
      expect(
        const ListUpdateAt<int>(1, 2),
        isNot(const ListUpdateAt<int>(2, 2)),
      );
      expect(const ListAppend<int>(1), isNot(const ListAppend<num>(1)));
    });
  });

  group('MapPatchOp details', () {
    test('replaceAll copies, hashes, and stringifies exactly', () {
      const op = MapPatchOp<String, int>.replaceAll({'a': 1});
      final result = op.apply({'z': 9});
      expect(result, {'a': 1});
      expect(identical(result, const {'a': 1}), isFalse);
      expect(op.hashCode, const MapReplaceAll<String, int>({'a': 1}).hashCode);
      expect(op.toString(), "MapPatchOp<String, int>.replaceAll({a: 1})");
    });

    test('put and remove hash and stringify exactly', () {
      const put = MapPatchOp<String, int>.put('a', 1);
      const remove = MapPatchOp<String, int>.remove('a');
      expect(put.hashCode, Object.hash('a', 1));
      expect(put.toString(), "MapPatchOp<String, int>.put(a, 1)");
      expect(remove.hashCode, 'a'.hashCode);
      expect(remove.toString(), "MapPatchOp<String, int>.remove(a)");
    });

    test('equality distinguishes every payload and generic type', () {
      expect(
        const MapReplaceAll<String, int>({'a': 1}),
        const MapReplaceAll<String, int>({'a': 1}),
      );
      expect(
        const MapReplaceAll<String, int>({'a': 1}),
        isNot(const MapReplaceAll<String, int>({'a': 2})),
      );
      const narrowerReplace = MapReplaceAll<String, int>({'a': 1});
      const widerReplace = MapReplaceAll<String, num>({'a': 1});
      expect(narrowerReplace == widerReplace, isFalse);
      expect(widerReplace == narrowerReplace, isFalse);
      expect(
        const MapPut<String, int>('a', 1),
        isNot(const MapPut<String, int>('b', 1)),
      );
      expect(
        const MapPut<String, int>('a', 1),
        isNot(const MapPut<String, int>('a', 2)),
      );
      expect(
        const MapRemove<String, int>('a'),
        isNot(const MapRemove<String, int>('b')),
      );
      expect(
        const MapPut<String, int>('a', 1),
        isNot(const MapPut<String, num>('a', 1)),
      );
    });
  });

  group('ListPatchDelta details', () {
    test('diff handles empty, deep-equal, append, removal, update, and structural cases', () {
      expect(ListPatchDelta.diff<int>([], [1, 2]).ops, const [
        ListPatchOp<int>.append(1),
        ListPatchOp<int>.append(2),
      ]);
      expect(ListPatchDelta.diff<int>([1, 2], []).ops, const [
        ListPatchOp<int>.removeAt(1),
        ListPatchOp<int>.removeAt(0),
      ]);
      expect(
        ListPatchDelta.diff<List<int>>(
          [
            [1],
          ],
          [
            [1],
          ],
        ).isEmpty,
        isTrue,
      );
      expect(ListPatchDelta.diff<int>([1, 2, 3], [1, 9, 8]).ops, const [
        ListPatchOp<int>.updateAt(1, 9),
        ListPatchOp<int>.updateAt(2, 8),
      ]);
      expect(ListPatchDelta.diff<int>([1, 3], [1, 2, 3]).ops, const [
        ListPatchOp<int>.replaceAll([1, 2, 3]),
      ]);
    });

    test('empty apply and compose preserve identity and instances', () {
      final target = <int>[1, 2];
      final empty = ListPatchDelta<int>.empty();
      final delta = ListPatchDelta<int>(const [ListPatchOp<int>.append(3)]);
      expect(empty.apply(target), same(target));
      expect(empty.compose(delta), same(delta));
      expect(delta.compose(empty), same(delta));
      expect(empty.invert(target).isEmpty, isTrue);
    });

    test(
      'nonempty compose concatenates and invert restores the before list',
      () {
        final before = <int>[1];
        final first = ListPatchDelta<int>(const [ListPatchOp<int>.append(2)]);
        final second = ListPatchDelta<int>(const [ListPatchOp<int>.append(3)]);
        final composed = first.compose(second);
        expect(composed.ops, const [
          ListPatchOp<int>.append(2),
          ListPatchOp<int>.append(3),
        ]);
        expect(composed.apply(before), [1, 2, 3]);
        expect(composed.invert(before).apply(composed.apply(before)), before);
      },
    );

    test('toWire, equality, hash, and string cover every op', () {
      final delta = ListPatchDelta<int>(const [
        ListPatchOp<int>.replaceAll([1]),
        ListPatchOp<int>.append(2),
        ListPatchOp<int>.removeAt(0),
        ListPatchOp<int>.updateAt(0, 3),
      ]);
      expect(delta.toWire(), {
        'ops': [
          {
            'op': 'replaceAll',
            'items': [1],
          },
          {'op': 'append', 'item': 2},
          {'op': 'removeAt', 'index': 0},
          {'op': 'updateAt', 'index': 0, 'item': 3},
        ],
      });
      expect(delta, ListPatchDelta<int>(delta.ops));
      expect(delta.hashCode, Object.hashAll(delta.ops));
      expect(delta.toString(), 'ListPatchDelta<int>(${delta.ops})');
    });
  });

  group('MapPatchDelta details', () {
    test('diff handles empty, changed, added, removed, and null values', () {
      expect(MapPatchDelta.diff<String, int>({}, {'a': 1}).ops, const [
        MapPatchOp<String, int>.put('a', 1),
      ]);
      expect(MapPatchDelta.diff<String, int>({'a': 1}, {}).ops, const [
        MapPatchOp<String, int>.remove('a'),
      ]);
      expect(
        MapPatchDelta.diff<String, int?>({'a': 1}, {'a': null}).ops,
        const [MapPatchOp<String, int?>.put('a', null)],
      );
    });

    test('empty apply and compose preserve identity and instances', () {
      final target = <String, int>{'a': 1};
      final empty = MapPatchDelta<String, int>.empty();
      final delta = MapPatchDelta<String, int>(const [
        MapPatchOp<String, int>.put('b', 2),
      ]);
      expect(empty.apply(target), same(target));
      expect(empty.compose(delta), same(delta));
      expect(delta.compose(empty), same(delta));
      expect(empty.invert(target).isEmpty, isTrue);
    });

    test(
      'nonempty compose concatenates and invert restores the before map',
      () {
        final before = <String, int>{'a': 1};
        final first = MapPatchDelta<String, int>(const [
          MapPatchOp<String, int>.put('b', 2),
        ]);
        final second = MapPatchDelta<String, int>(const [
          MapPatchOp<String, int>.remove('a'),
        ]);
        final composed = first.compose(second);
        expect(composed.ops, const [
          MapPatchOp<String, int>.put('b', 2),
          MapPatchOp<String, int>.remove('a'),
        ]);
        expect(composed.apply(before), {'b': 2});
        expect(composed.invert(before).apply(composed.apply(before)), before);
      },
    );

    test('toWire, toWireSteps, equality, hash, and string cover every op', () {
      final delta = MapPatchDelta<String, int>(const [
        MapPatchOp<String, int>.replaceAll({'a': 1}),
        MapPatchOp<String, int>.put('b', 2),
        MapPatchOp<String, int>.remove('a'),
      ]);
      final steps = <Object?>[
        {
          'op': 'replaceAll',
          'entries': {'a': 1},
        },
        {'op': 'put', 'key': 'b', 'value': 2},
        {'op': 'remove', 'key': 'a'},
      ];
      expect(delta.toWire(), {'ops': steps});
      expect(delta.toWireSteps(), steps);
      expect(delta, MapPatchDelta<String, int>(delta.ops));
      expect(delta.hashCode, Object.hashAll(delta.ops));
      expect(delta.toString(), 'MapPatchDelta<String, int>(${delta.ops})');
    });
  });
}

final class _ValuePatch implements ZorphyPatch<int> {
  final int? value;
  const _ValuePatch(this.value);

  @override
  bool get isEmpty => value == null;
  @override
  bool get isNotEmpty => !isEmpty;
  @override
  int apply(int target) => value ?? target;
  @override
  ZorphyPatch<int> compose(covariant ZorphyPatch<int> next) =>
      next.isEmpty ? this : next;
  @override
  ZorphyPatch<int> invert(int before) => _ValuePatch(before);
  @override
  Map<String, Object?> toWire() => value == null ? {} : {'value': value};
  @override
  Set<String> get changedPaths =>
      value == null ? const <String>{} : const <String>{'/value'};
}

final class _StringPatch implements ZorphyPatch<String> {
  final String? value;
  const _StringPatch(this.value);
  const _StringPatch.empty() : value = null;

  @override
  bool get isEmpty => value == null;
  @override
  bool get isNotEmpty => !isEmpty;
  @override
  String apply(String target) => value ?? target;
  @override
  ZorphyPatch<String> compose(covariant ZorphyPatch<String> next) =>
      next.isEmpty ? this : next;
  @override
  ZorphyPatch<String> invert(String before) => _StringPatch(before);
  @override
  Map<String, Object?> toWire() => value == null ? {} : {'value': value};
  @override
  Set<String> get changedPaths =>
      value == null ? const <String>{} : const <String>{'/value'};
  @override
  String toString() => value == null
      ? 'PatchValue<String>.unchanged()'
      : 'PatchValue<String>.set($value)';
}
