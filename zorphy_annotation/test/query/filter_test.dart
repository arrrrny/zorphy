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

final Field<Item, String> name = Field<Item, String>(
  'name',
  (item) => item.name,
);
final Field<Item, int> qty = Field<Item, int>('qty', (item) => item.qty);
final Field<Item, List<String>> tags = Field<Item, List<String>>(
  'tags',
  (item) => item.tags,
);
final Field<Item, Map<String, List<int>>> attrs =
    Field<Item, Map<String, List<int>>>('attrs', (item) => item.attrs);
final Field<Item, Set<int>> ids = Field<Item, Set<int>>(
  'ids',
  (item) => item.ids,
);
final Field<Item, Map<String, int?>> meta = Field<Item, Map<String, int?>>(
  'meta',
  (item) => item.meta,
);
final Field<Item, DateTime?> at = Field<Item, DateTime?>(
  'at',
  (item) => item.at,
);
final Field<Item, Object?> payload = Field<Item, Object?>(
  'payload',
  (item) => item.payload,
);

/// A descriptor-only field: no getter, so it cannot be evaluated in memory.
final Field<Item, String> missing = Field<Item, String>('missing');
final Field<Item, int> missingInt = Field<Item, int>('missingInt');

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
      final filters = <Filter<Item>>[
        Eq<Item, String>(missing, 'x'),
        Neq<Item, String>(missing, 'x'),
        Gt<Item, int>(missingInt, 1),
        Gte<Item, int>(missingInt, 1),
        Lt<Item, int>(missingInt, 1),
        Lte<Item, int>(missingInt, 1),
        Contains<Item, String>(missing, 'x'),
        InList<Item, String>(missing, ['x']),
      ];
      for (final filter in filters) {
        final field = filter is InList<Item, String>
            ? missing
            : filter is Gt<Item, int>
            ? missingInt
            : filter is Gte<Item, int>
            ? missingInt
            : filter is Lt<Item, int>
            ? missingInt
            : filter is Lte<Item, int>
            ? missingInt
            : missing;
        expect(
          () => filter.matches(const Item()),
          _stateErrorNaming(field.name),
          reason: filter.runtimeType.toString(),
        );
      }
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
  });

  group('toJson speaks Map<String, Object?>', () {
    test('every filter and override returns Map<String, Object?>', () {
      final identity = Field<dynamic, dynamic>('itself', (value) => value);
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
}
