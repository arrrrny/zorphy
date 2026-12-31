import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// Paired test for the `zorphy_predicates_operators.dart` part (zorphy#1371):
// the atomic operator classes own their `matches` evaluation and `toWire`
// encoding. Asserted directly here; the public wire round-trips also live in
// `zorphy_query_predicates_test.dart`.

final class Item {
  final String id;
  final int qty;
  final String? note;
  final List<String> tags;

  const Item(this.id, this.qty, [this.note, this.tags = const []]);
}

final class ItemFields {
  const ItemFields();

  static const id = ZorphyField<Item, String>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: _getId,
    set: _setId,
  );
  static const qty = ZorphyField<Item, int>(
    name: 'qty',
    jsonKey: 'qty',
    pointer: '/qty',
    get: _getQty,
    set: _setQty,
  );
  static const note = ZorphyField<Item, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: _getNote,
    set: _setNote,
  );
  static const tags = ZorphyField<Item, List<String>>(
    name: 'tags',
    jsonKey: 'tags',
    pointer: '/tags',
    get: _getTags,
    set: _setTags,
  );

  static String _getId(Item instance) => instance.id;
  static Item _setId(Item instance, String value) =>
      Item(value, instance.qty, instance.note, instance.tags);
  static int _getQty(Item instance) => instance.qty;
  static Item _setQty(Item instance, int value) =>
      Item(instance.id, value, instance.note, instance.tags);
  static String? _getNote(Item instance) => instance.note;
  static Item _setNote(Item instance, Object? value) =>
      Item(instance.id, instance.qty, value as String?, instance.tags);
  static List<String> _getTags(Item instance) => instance.tags;
  static Item _setTags(Item instance, List<String> value) =>
      Item(instance.id, instance.qty, instance.note, value);
}

void main() {
  final item = const Item('a1', 3, 'widget');

  test(
    'operators part: equality/inequality/membership/null match and encode',
    () {
      expect(ZorphyEquals(ItemFields.id, 'a1').matches(item), isTrue);
      expect(ZorphyEquals(ItemFields.id, 'a1').toWire(), {
        'field': '/id',
        'op': 'eq',
        'value': 'a1',
      });
      expect(ZorphyNotEquals(ItemFields.id, 'a1').matches(item), isFalse);
      expect(ZorphyNotEquals(ItemFields.id, 'zz').toWire(), {
        'field': '/id',
        'op': 'neq',
        'value': 'zz',
      });
      expect(ZorphyIn(ItemFields.qty, [1, 2, 3]).matches(item), isTrue);
      expect(ZorphyIn(ItemFields.qty, const [1, 2]).toWire(), {
        'field': '/qty',
        'op': 'in',
        'value': [1, 2],
      });
      expect(
        ZorphyIsNull(ItemFields.note).matches(const Item('x', 1, 'present')),
        isFalse,
      );
      expect(ZorphyIsNull(ItemFields.note).toWire(), {
        'field': '/note',
        'op': 'isNull',
      });
      expect(ZorphyIsNotNull(ItemFields.note).matches(item), isTrue);
      expect(ZorphyIsNotNull(ItemFields.note).toWire(), {
        'field': '/note',
        'op': 'isNotNull',
      });
    },
  );

  test('operators part: ordering/containment/prefix match and encode', () {
    expect(ZorphyLessThan(ItemFields.qty, 5).matches(item), isTrue);
    expect(ZorphyLessThan(ItemFields.qty, 5).toWire(), {
      'field': '/qty',
      'op': 'lt',
      'value': 5,
    });
    expect(ZorphyLessThanOrEqual(ItemFields.qty, 3).matches(item), isTrue);
    expect(ZorphyGreaterThan(ItemFields.qty, 2).matches(item), isTrue);
    expect(ZorphyGreaterThanOrEqual(ItemFields.qty, 3).matches(item), isTrue);
    // strictly-greater / strictly-less must still match: the `== 0` mutants
    // of the `>=` / `<=` guards would drop these.
    expect(ZorphyGreaterThanOrEqual(ItemFields.qty, 2).matches(item), isTrue);
    expect(ZorphyLessThanOrEqual(ItemFields.qty, 5).matches(item), isTrue);
    expect(ZorphyContains(ItemFields.note, 'wid').matches(item), isTrue);
    expect(
      ZorphyContains(ItemFields.note, 'wid', caseSensitive: false).toWire(),
      {
        'field': '/note',
        'op': 'contains',
        'value': 'wid',
        'caseSensitive': false,
      },
    );
    expect(ZorphyStartsWith(ItemFields.id, 'a').matches(item), isTrue);
    expect(ZorphyStartsWith(ItemFields.id, 'a').toWire(), {
      'field': '/id',
      'op': 'startsWith',
      'value': 'a',
    });
    // non-matching ordering / containment / prefix
    expect(ZorphyLessThan(ItemFields.qty, 1).matches(item), isFalse);
    expect(ZorphyContains(ItemFields.note, 'zzz').matches(item), isFalse);
    expect(ZorphyStartsWith(ItemFields.id, 'z').matches(item), isFalse);
  });

  test('operators part: equality is deep for collection values', () {
    final withTags = const Item('a1', 3, 'widget', ['x', 'y']);
    expect(
      ZorphyEquals(ItemFields.tags, ['x', 'y']).matches(withTags),
      isTrue,
      reason: 'deep equality, not shallow ==',
    );
    expect(
      ZorphyNotEquals(ItemFields.tags, ['x', 'y']).matches(withTags),
      isFalse,
      reason: 'deep equality negation',
    );
    expect(
      ZorphyIn(ItemFields.tags, [
        ['x', 'y'],
      ]).matches(withTags),
      isTrue,
    );
    expect(
      ZorphyIn(ItemFields.tags, [
        ['x'],
      ]).matches(withTags),
      isFalse,
    );
  });

  test('operators part: ZorphyIn snapshots the input list', () {
    final values = <int>[1];
    final filter = ZorphyIn(ItemFields.qty, values);
    values.add(2);
    expect(
      filter.matches(const Item('x', 2)),
      isFalse,
      reason: 'snapshot: the appended value is not in the in-list',
    );
  });

  // ---- issue #1589: hoist field.get(instance), index large ZorphyIn sets ----
  // The defect: matches called field.get(instance) once per candidate. These
  // counting-getter tests fail on unfixed code (get invoked per candidate)
  // and pin the hoisted single call; the collection/mixed guards pin that the
  // large-set path still uses deep equality for collection candidates.

  test('ZorphyIn invokes field.get exactly once on a large scalar list (issue #1589)', () {
    var gets = 0;
    final countingQty = ZorphyField<Item, int>(
      name: 'qty',
      jsonKey: 'qty',
      pointer: '/qty',
      get: (item) {
        gets++;
        return item.qty;
      },
      set: (item, value) => Item(item.id, value, item.note, item.tags),
    );
    // 20 scalar candidates (> 8): the set-index path; 7 is present late.
    final filter = ZorphyIn(countingQty, List<int>.generate(20, (i) => i));
    expect(filter.matches(const Item('a1', 7)), isTrue);
    expect(
      gets,
      1,
      reason: 'field.get must be invoked exactly once per matches call (AC1)',
    );
  });

  test('ZorphyIn invokes field.get exactly once when the large scalar list misses (issue #1589)', () {
    var gets = 0;
    final countingQty = ZorphyField<Item, int>(
      name: 'qty',
      jsonKey: 'qty',
      pointer: '/qty',
      get: (item) {
        gets++;
        return item.qty;
      },
      set: (item, value) => Item(item.id, value, item.note, item.tags),
    );
    final filter = ZorphyIn(countingQty, List<int>.generate(20, (i) => i));
    expect(filter.matches(const Item('a1', 999)), isFalse);
    expect(
      gets,
      1,
      reason: 'field.get must be invoked exactly once per matches call (AC1)',
    );
  });

  test('ZorphyIn large collection-candidate list keeps deep equality (issue #1589)', () {
    final withTags = const Item('a1', 3, 'widget', ['x', 'y']);
    // 12 collection candidates (> 8); the target is deep-equal but not
    // identical, so a shallow/identity Set would miss it.
    final candidates = <List<String>>[
      for (var i = 0; i < 12; i++) i == 5 ? ['x', 'y'] : ['n$i'],
    ];
    expect(
      ZorphyIn(ItemFields.tags, candidates).matches(withTags),
      isTrue,
      reason: 'collection candidates keep deep-equality membership at scale',
    );
  });

  test('ZorphyIn large mixed list finds a scalar actual via the index (issue #1589)', () {
    final row = <String, dynamic>{'id': 'r1', 'val': 7};
    final valField = ZorphyField<Map<String, dynamic>, Object?>(
      name: 'val',
      jsonKey: 'val',
      pointer: '/val',
      get: (row) => row['val'],
      set: (row, value) => row,
    );
    // interleaved collections and scalars (> 8 total); scalar 7 is present.
    final candidates = <Object?>[
      ['a'],
      ['b'],
      ['c'],
      ['d'],
      for (var i = 0; i < 12; i++) i,
      ['z'],
    ];
    expect(
      ZorphyIn(valField, candidates).matches(row),
      isTrue,
      reason:
          'scalar actual found via the index despite interleaved collections',
    );
  });

  test(
    'ZorphyIn large all-Map candidate list keeps deep equality (issue #1589)',
    () {
      final row = <String, dynamic>{
        'id': 'r1',
        'meta': {'k': 1},
      };
      final metaField = ZorphyField<Map<String, dynamic>, Map<String, int>>(
        name: 'meta',
        jsonKey: 'meta',
        pointer: '/meta',
        get: (row) => row['meta'] as Map<String, int>,
        set: (row, value) => row,
      );
      // 10 Map candidates (> 8); the target is deep-equal but a different
      // instance, so an identity Set would miss it.
      final candidates = <Map<String, int>>[
        for (var i = 0; i < 10; i++) i == 4 ? {'k': 1} : {'k': i},
      ];
      expect(
        ZorphyIn(metaField, candidates).matches(row),
        isTrue,
        reason: 'Map candidates keep deep-equality membership at scale',
      );
    },
  );

  test(
    'ZorphyIn large all-Set candidate list keeps deep equality (issue #1589)',
    () {
      final row = <String, dynamic>{
        'id': 'r1',
        'flags': {1, 2},
      };
      final flagsField = ZorphyField<Map<String, dynamic>, Set<int>>(
        name: 'flags',
        jsonKey: 'flags',
        pointer: '/flags',
        get: (row) => row['flags'] as Set<int>,
        set: (row, value) => row,
      );
      // 10 Set candidates (> 8); the target is deep-equal but a different
      // instance.
      final candidates = <Set<int>>[
        for (var i = 0; i < 10; i++) i == 4 ? {1, 2} : {i},
      ];
      expect(
        ZorphyIn(flagsField, candidates).matches(row),
        isTrue,
        reason: 'Set candidates keep deep-equality membership at scale',
      );
    },
  );
}
