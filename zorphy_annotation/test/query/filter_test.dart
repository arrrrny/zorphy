import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// A hand-written fixture mirroring a generated descriptor set: scalar,
/// nullable, and collection fields over one entity type.
final class Item {
  final String name;
  final int qty;
  final List<String> tags;
  final Map<String, List<int>> attrs;
  final Map<String, int?> meta;
  final Set<int> ids;
  final DateTime? at;
  final Object? payload;

  const Item({
    this.name = 'alpha',
    this.qty = 10,
    this.tags = const ['red', 'blue'],
    this.attrs = const {
      'k': [1, 2],
    },
    this.meta = const {'a': 1},
    this.ids = const {1, 2},
    this.at,
    this.payload,
  });
}

final ZorphyDescriptorField<Item, String> name =
    ZorphyDescriptorField<Item, String>('name', (item) => item.name);
final ZorphyDescriptorField<Item, int> qty = ZorphyDescriptorField<Item, int>(
  'qty',
  (item) => item.qty,
);
final ZorphyDescriptorField<Item, List<String>> tags =
    ZorphyDescriptorField<Item, List<String>>('tags', (item) => item.tags);
final ZorphyDescriptorField<Item, Map<String, List<int>>> attrs =
    ZorphyDescriptorField<Item, Map<String, List<int>>>(
      'attrs',
      (item) => item.attrs,
    );
final ZorphyDescriptorField<Item, Set<int>> ids =
    ZorphyDescriptorField<Item, Set<int>>('ids', (item) => item.ids);
final ZorphyDescriptorField<Item, Map<String, int?>> meta =
    ZorphyDescriptorField<Item, Map<String, int?>>('meta', (item) => item.meta);
final ZorphyDescriptorField<Item, DateTime?> at =
    ZorphyDescriptorField<Item, DateTime?>('at', (item) => item.at);
final ZorphyDescriptorField<Item, Object?> payload =
    ZorphyDescriptorField<Item, Object?>('payload', (item) => item.payload);

/// A fixture with nested collection fields — lists of lists and lists of sets —
/// so `Has` can be shown to match elements structurally rather than by identity.
final class Grid {
  final List<List<String>> cells;
  final List<Set<String>> sets;

  const Grid(this.cells, this.sets);
}

final ZorphyDescriptorField<Grid, List<List<String>>> cells =
    ZorphyDescriptorField<Grid, List<List<String>>>('cells', (g) => g.cells);
final ZorphyDescriptorField<Grid, List<Set<String>>> setList =
    ZorphyDescriptorField<Grid, List<Set<String>>>('sets', (g) => g.sets);

/// A descriptor-only field: no getter, so it cannot be evaluated in memory.
final ZorphyDescriptorField<Item, String> missing =
    ZorphyDescriptorField<Item, String>('missing');
final ZorphyDescriptorField<Item, int> missingInt =
    ZorphyDescriptorField<Item, int>('missingInt');
final ZorphyDescriptorField<Item, List<String>> missingList =
    ZorphyDescriptorField<Item, List<String>>('missingList');

/// A Comparable base and a subclass that inherits its `compareTo`.
class Rank implements Comparable<Rank> {
  final int value;

  const Rank(this.value);

  @override
  int compareTo(Rank other) => value.compareTo(other.value);
}

class SpecialRank extends Rank {
  const SpecialRank(super.value);
}

Matcher _stateErrorNaming(String fieldName) => throwsA(
  isA<StateError>().having(
    (error) => error.message,
    'message',
    contains(fieldName),
  ),
);

void main() {
  group('a getter-less field is a descriptive StateError', () {
    test('Eq, Neq, Gt, Gte, Lt, Lte, Contains and InList name the field', () {
      final cases = <(Filter<Item>, ZorphyDescriptorField<dynamic, dynamic>)>[
        (Eq<Item, String>(missing, 'x'), missing),
        (Neq<Item, String>(missing, 'x'), missing),
        (Gt<Item, int>(missingInt, 1), missingInt),
        (Gte<Item, int>(missingInt, 1), missingInt),
        (Lt<Item, int>(missingInt, 1), missingInt),
        (Lte<Item, int>(missingInt, 1), missingInt),
        (Contains<Item, String>(missing, 'x'), missing),
        (InList<Item, String>(missing, ['x']), missing),
      ];
      for (final (filter, field) in cases) {
        expect(
          () => filter.matches(const Item()),
          _stateErrorNaming(field.name),
          reason: filter.runtimeType.toString(),
        );
      }
    });

    test('Nested and Has name the field', () {
      final identity = ZorphyDescriptorField<dynamic, dynamic>(
        'itself',
        (value) => value,
      );
      expect(
        () => Nested<Item, String>(
          missing,
          Eq<dynamic, dynamic>(identity, 'x'),
        ).matches(const Item()),
        _stateErrorNaming('missing'),
      );
      expect(
        () => Has<Item, String>(missingList, 'x').matches(const Item()),
        _stateErrorNaming('missingList'),
      );
    });

    test('a present getter returning null is not a missing getter', () {
      expect(Eq<Item, DateTime?>(at, null).matches(const Item()), isTrue);
      expect(
        Gt<Item, DateTime?>(at, DateTime(2020)).matches(const Item()),
        isFalse,
      );
      expect(
        Contains<Item, DateTime?>(at, DateTime(2020)).matches(const Item()),
        isFalse,
      );
    });
  });

  group('comparable filters never throw on mismatched types', () {
    final intItem = const Item(payload: 42);
    final stringItem = const Item(payload: 'alpha');
    final dateItem = Item(payload: DateTime(2026, 1, 2));

    test('int against String is false for all four boundaries', () {
      for (final filter in <Filter<Item>>[
        Gt<Item, Object?>(payload, 'str'),
        Gte<Item, Object?>(payload, 'str'),
        Lt<Item, Object?>(payload, 'str'),
        Lte<Item, Object?>(payload, 'str'),
      ]) {
        expect(filter.matches(intItem), isFalse);
      }
    });

    test('String against num is false for all four boundaries', () {
      for (final filter in <Filter<Item>>[
        Gt<Item, Object?>(payload, 5),
        Gte<Item, Object?>(payload, 5),
        Lt<Item, Object?>(payload, 5),
        Lte<Item, Object?>(payload, 5),
      ]) {
        expect(filter.matches(stringItem), isFalse);
      }
    });

    test('DateTime against num is false for all four boundaries', () {
      for (final filter in <Filter<Item>>[
        Gt<Item, Object?>(payload, 5),
        Gte<Item, Object?>(payload, 5),
        Lt<Item, Object?>(payload, 5),
        Lte<Item, Object?>(payload, 5),
      ]) {
        expect(filter.matches(dateItem), isFalse);
      }
    });

    test('same-runtime-type values still compare', () {
      final atItem = Item(at: DateTime(2026, 1, 2));
      expect(
        Gt<Item, DateTime?>(at, DateTime(2026, 1, 1)).matches(atItem),
        isTrue,
      );
      expect(
        Lt<Item, DateTime?>(at, DateTime(2026, 1, 3)).matches(atItem),
        isTrue,
      );
      expect(
        Gte<Item, DateTime?>(at, DateTime(2026, 1, 2)).matches(atItem),
        isTrue,
      );
      expect(
        Lte<Item, DateTime?>(at, DateTime(2026, 1, 2)).matches(atItem),
        isTrue,
      );
    });

    test('a Comparable subclass still compares with its base', () {
      final specialItem = Item(payload: const SpecialRank(2));
      expect(
        Gt<Item, Object?>(payload, const Rank(1)).matches(specialItem),
        isTrue,
      );
      expect(
        Lt<Item, Object?>(payload, const Rank(3)).matches(specialItem),
        isTrue,
      );
      expect(
        Gt<Item, Object?>(payload, const Rank(3)).matches(specialItem),
        isFalse,
      );
      expect(
        Gt<Item, Object?>(
          payload,
          const SpecialRank(1),
        ).matches(Item(payload: const Rank(2))),
        isTrue,
      );
    });

    test('int and double compare as num', () {
      expect(Gt<Item, Object?>(payload, 41.5).matches(intItem), isTrue);
      expect(Lt<Item, Object?>(payload, 42.5).matches(intItem), isTrue);
      expect(Gte<Item, Object?>(payload, 42.0).matches(intItem), isTrue);
      expect(Lte<Item, Object?>(payload, 42.0).matches(intItem), isTrue);
    });

    test('each boundary keeps its inclusive or exclusive edge', () {
      expect(Gt<Item, int>(qty, 10).matches(const Item()), isFalse);
      expect(Gte<Item, int>(qty, 10).matches(const Item()), isTrue);
      expect(Lt<Item, int>(qty, 10).matches(const Item()), isFalse);
      expect(Lte<Item, int>(qty, 10).matches(const Item()), isTrue);
    });
  });

  group('collection equality is deep', () {
    const item = Item(
      tags: ['x', 'y'],
      attrs: {
        'k': [1, 2],
      },
      ids: {1, 2},
    );

    test('Eq compares List, Map and Set values structurally', () {
      expect(Eq<Item, List<String>>(tags, ['x', 'y']).matches(item), isTrue);
      expect(Eq<Item, List<String>>(tags, ['y', 'x']).matches(item), isFalse);
      expect(Eq<Item, List<String>>(tags, ['x']).matches(item), isFalse);

      expect(
        Eq<Item, Map<String, List<int>>>(attrs, {
          'k': [1, 2],
        }).matches(item),
        isTrue,
      );
      expect(
        Eq<Item, Map<String, List<int>>>(attrs, {
          'k': [2, 1],
        }).matches(item),
        isFalse,
      );
      expect(
        Eq<Item, Map<String, List<int>>>(attrs, {
          'k': [1, 2],
          'j': [],
        }).matches(item),
        isFalse,
      );

      expect(Eq<Item, Set<int>>(ids, {2, 1}).matches(item), isTrue);
      expect(Eq<Item, Set<int>>(ids, {1}).matches(item), isFalse);
    });

    test('Neq is the deep-equality negation', () {
      expect(Neq<Item, List<String>>(tags, ['x', 'y']).matches(item), isFalse);
      expect(Neq<Item, List<String>>(tags, ['x']).matches(item), isTrue);
    });

    test('InList compares collection elements deeply', () {
      expect(
        InList<Item, List<String>>(tags, [
          ['a'],
          ['x', 'y'],
        ]).matches(item),
        isTrue,
      );
      expect(
        InList<Item, List<String>>(tags, [
          ['a'],
          ['x'],
        ]).matches(item),
        isFalse,
      );
    });

    test('a scalar still compares with ==', () {
      expect(Eq<Item, String>(name, 'alpha').matches(item), isTrue);
      expect(Eq<Item, String>(name, 'beta').matches(item), isFalse);
      expect(Neq<Item, String>(name, 'alpha').matches(item), isFalse);
    });

    test('Map equality compares keys, not only values', () {
      final keyed = const Item(meta: {'a': 1});
      expect(
        Eq<Item, Map<String, int?>>(meta, {'a': 1}).matches(keyed),
        isTrue,
      );
      expect(
        Eq<Item, Map<String, int?>>(meta, {'b': 1}).matches(keyed),
        isFalse,
      );
    });

    test('an identical self-referential collection terminates', () {
      final cyclic = <String, Object?>{};
      cyclic['self'] = cyclic;
      final cyclicItem = Item(payload: cyclic);
      expect(Eq<Item, Object?>(payload, cyclic).matches(cyclicItem), isTrue);
      expect(Neq<Item, Object?>(payload, cyclic).matches(cyclicItem), isFalse);
    });

    test('independently built cyclic collections compare without overflow', () {
      final listA = <Object?>[];
      listA.add(listA);
      final listB = <Object?>[];
      listB.add(listB);
      expect(
        Eq<Item, Object?>(payload, listB).matches(Item(payload: listA)),
        isTrue,
      );

      final mapA = <String, Object?>{};
      mapA['self'] = mapA;
      final mapB = <String, Object?>{};
      mapB['self'] = mapB;
      expect(
        Eq<Item, Object?>(payload, mapB).matches(Item(payload: mapA)),
        isTrue,
      );

      final setA = <Object?>{};
      setA.add(setA);
      final setB = <Object?>{};
      setB.add(setB);
      expect(
        Eq<Item, Object?>(payload, setB).matches(Item(payload: setA)),
        isTrue,
      );
    });

    test('a cyclic mismatch still reports false', () {
      final listA = <Object?>[];
      listA.add(listA);
      listA.add(1);
      final listB = <Object?>[];
      listB.add(listB);
      listB.add(2);
      expect(
        Eq<Item, Object?>(payload, listB).matches(Item(payload: listA)),
        isFalse,
      );

      final mapA = <String, Object?>{};
      mapA['self'] = mapA;
      mapA['x'] = 1;
      final mapB = <String, Object?>{};
      mapB['self'] = mapB;
      mapB['x'] = 2;
      expect(
        Eq<Item, Object?>(payload, mapB).matches(Item(payload: mapA)),
        isFalse,
      );
    });

    test('shared structure compares once, not exponentially', () {
      List<Object?> diamond(int depth) {
        Object? node = <Object?>[];
        for (var i = 0; i < depth; i++) {
          node = <Object?>[node, node];
        }
        return node as List<Object?>;
      }

      // Without memoization this is 2^64 comparisons of the same pairs.
      expect(
        Eq<Item, Object?>(
          payload,
          diamond(64),
        ).matches(Item(payload: diamond(64))),
        isTrue,
      );
    });

    test('Contains compares collection elements deeply', () {
      final nested = Item(
        payload: [
          ['x', 'y'],
        ],
      );
      expect(
        Contains<Item, Object?>(payload, ['x', 'y']).matches(nested),
        isTrue,
      );
      expect(
        Contains<Item, Object?>(payload, ['y', 'x']).matches(nested),
        isFalse,
      );
    });

    test('NaN keeps scalar == semantics', () {
      final nanItem = Item(payload: double.nan);
      expect(Eq<Item, Object?>(payload, double.nan).matches(nanItem), isFalse);
      expect(Neq<Item, Object?>(payload, double.nan).matches(nanItem), isTrue);
      expect(
        InList<Item, Object?>(payload, [double.nan]).matches(nanItem),
        isFalse,
      );
    });
  });

  group('toJson speaks Map<String, Object?>', () {
    test('every filter and override returns Map<String, Object?>', () {
      final identity = ZorphyDescriptorField<dynamic, dynamic>(
        'itself',
        (value) => value,
      );
      final filters = <Filter<Item>>[
        Filter.always<Item>(),
        Eq<Item, String>(name, 'alpha'),
        Neq<Item, String>(name, 'alpha'),
        Gt<Item, int>(qty, 1),
        Gte<Item, int>(qty, 1),
        Lt<Item, int>(qty, 1),
        Lte<Item, int>(qty, 1),
        Contains<Item, String>(name, 'a'),
        InList<Item, int>(qty, [1, 2]),
        And<Item>([Eq<Item, String>(name, 'alpha')]),
        Or<Item>([Eq<Item, String>(name, 'alpha')]),
        Nested<Item, String>(name, Eq<dynamic, dynamic>(identity, 'alpha')),
        Not<Item>(Eq<Item, String>(name, 'alpha')),
        Has<Item, String>(tags, 'red'),
      ];
      for (final filter in filters) {
        final Map<String, Object?> json = filter.toJson();
        expect(json, isA<Map<String, Object?>>());
      }
    });

    test('the JSON shape is preserved', () {
      expect(Eq<Item, String>(name, 'alpha').toJson(), {'name': 'alpha'});
      expect(Neq<Item, String>(name, 'alpha').toJson(), {
        'name': {'neq': 'alpha'},
      });
      expect(And<Item>([Eq<Item, String>(name, 'alpha')]).toJson(), {
        'and': [
          {'name': 'alpha'},
        ],
      });
    });
  });

  group('different collection types are not equal (deep fallback)', () {
    test('Eq between a List and a Map/Set is false (falls through to the != fallback)', () {
      final listItem = Item(payload: [1, 2, 3]);
      final mapItem = Item(payload: {'a': 1});
      final setItem = Item(payload: {1, 2, 3});
      // List vs Map, List vs Set, Map vs List reach the _compareCollections
      // fallback (L109) with two different collection types, where `==` is
      // false; the mutant `a != b` would wrongly report them equal.
      expect(Eq<Item, Object?>(payload, {'a': 1}).matches(listItem), isFalse);
      expect(Eq<Item, Object?>(payload, {1, 2, 3}).matches(listItem), isFalse);
      expect(Eq<Item, Object?>(payload, [1]).matches(mapItem), isFalse);
      expect(Eq<Item, Object?>(payload, [1]).matches(setItem), isFalse);
      expect(Neq<Item, Object?>(payload, {'a': 1}).matches(listItem), isTrue);
      // Neq for the reverse Map pairing and both Set pairings (List vs Map,
      // Set vs List, List vs Set).
      expect(Neq<Item, Object?>(payload, [1]).matches(mapItem), isTrue);
      expect(Neq<Item, Object?>(payload, {1, 2, 3}).matches(listItem), isTrue);
      expect(Neq<Item, Object?>(payload, [1]).matches(setItem), isTrue);
    });
  });

  group('Has matches collection elements deeply', () {
    test('matches a structurally equal nested list element', () {
      const grid = Grid([
        ['x', 'y'],
        ['z'],
      ], []);
      expect(Has<Grid, List<String>>(cells, ['x', 'y']).matches(grid), isTrue);
      expect(Has<Grid, List<String>>(cells, ['y', 'x']).matches(grid), isFalse);
    });

    test('matches a structurally equal nested set element', () {
      const grid = Grid([], [
        {'a', 'b'},
        {'c'},
      ]);
      expect(Has<Grid, Set<String>>(setList, {'a', 'b'}).matches(grid), isTrue);
      expect(
        Has<Grid, Set<String>>(setList, {'a', 'c'}).matches(grid),
        isFalse,
      );
    });
  });

  group('cyclic and deep-nesting behavior (#1548)', () {
    // A 1-cycle (one-element loop) versus a 2-cycle (two-element loop) must
    // not close as equal: the old filter.dart returned an unconditional `true`
    // on cycle re-entry and leaked the assumption through a pair-keyed memo,
    // so this was a false positive (#1548). The hardened ZorphyCollections
    // compares the cycles' minimal periods and returns false.
    test('a 1-cycle compared to a 2-cycle is false (not a false positive)', () {
      final one = <Object?>[];
      one.add(one); // period 1: one -> one
      final x = <Object?>[];
      final y = <Object?>[];
      x.add(y); // period 2: x <-> y
      y.add(x);

      expect(
        Eq<Item, Object?>(payload, y).matches(Item(payload: one)),
        isFalse,
        reason: '1-cycle vs 2-cycle must be false',
      );
      expect(
        Eq<Item, Object?>(payload, one).matches(Item(payload: y)),
        isFalse,
        reason: '1-cycle vs 2-cycle (swapped) must be false',
      );
      // A 1-cycle vs an isomorphic 1-cycle stays true (isomorphic cycles).
      final oneB = <Object?>[];
      oneB.add(oneB);
      expect(
        Eq<Item, Object?>(payload, oneB).matches(Item(payload: one)),
        isTrue,
      );
    });

    // Deep nesting past zorphyWireMaxDepth (64) is decided by the depth guard
    // as false instead of recursing to the stack limit (#1548). Two identical
    // 100-deep lists must NOT overflow and must be false beyond the wire limit.
    test(
      'deep nesting past zorphyWireMaxDepth is false and does not overflow',
      () {
        List<Object?> deep(int depth) {
          final root = <Object?>[];
          List<Object?> node = root;
          for (var i = 0; i < depth; i++) {
            final next = <Object?>[];
            node.add(next);
            node = next;
          }
          return root;
        }

        expect(
          Eq<Item, Object?>(
            payload,
            deep(100),
          ).matches(Item(payload: deep(100))),
          isFalse,
          reason: 'beyond zorphyWireMaxDepth the depth guard answers false, no StackOverflow',
        );
      },
    );

    // Deep nesting within the wire limit still compares equal (the guard is a
    // bound, not a blanket false): 64 is the documented wire depth.
    test('deep nesting within zorphyWireMaxDepth still compares equal', () {
      List<Object?> deep(int depth) {
        final root = <Object?>[];
        List<Object?> node = root;
        for (var i = 0; i < depth; i++) {
          final next = <Object?>[];
          node.add(next);
          node = next;
        }
        return root;
      }

      expect(
        Eq<Item, Object?>(payload, deep(64)).matches(Item(payload: deep(64))),
        isTrue,
      );
    });
  });
}
