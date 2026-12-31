import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// Paired test for the `zorphy_predicates_combinators.dart` part (zorphy#1371):
// logical combinators ([ZorphyAnd]/[ZorphyOr]/[ZorphyNot]/[ZorphyNested]), the
// typed ordering [ZorphySort] and the composite principal-key ordering
// [ZorphyKeySort] own their `matches` / `toWire` / `compare` / `sort` logic.

final class Item {
  final String id;
  final int qty;
  final String? note;
  final Object? mixed;

  const Item(this.id, this.qty, [this.note, this.mixed]);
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
  static const mixed = ZorphyField<Item, Object?>(
    name: 'mixed',
    jsonKey: 'mixed',
    pointer: '/mixed',
    get: _getMixed,
    set: _setMixed,
  );

  static final List<ZorphyField<Item, Object?>> all = List.unmodifiable([
    id.asObject,
    qty.asObject,
    note.asObject,
  ]);

  static String _getId(Item instance) => instance.id;
  static Item _setId(Item instance, String value) =>
      Item(value, instance.qty, instance.note, instance.mixed);
  static int _getQty(Item instance) => instance.qty;
  static Item _setQty(Item instance, int value) =>
      Item(instance.id, value, instance.note, instance.mixed);
  static String? _getNote(Item instance) => instance.note;
  static Item _setNote(Item instance, Object? value) =>
      Item(instance.id, instance.qty, value as String?, instance.mixed);
  static Object? _getMixed(Item instance) => instance.mixed;
  static Item _setMixed(Item instance, Object? value) =>
      Item(instance.id, instance.qty, instance.note, value);
}

/// Enum types of DIFFERENT runtime types, used to prove a sort must not order
/// cross-type enums by declaration `.index` (issue #1564).
enum _Alpha { alpha, beta }

/// A second enum type with a different ordinal layout than [_Alpha].
enum _BGamma { gamma, delta }

void main() {
  final a = const Item('a1', 1, 'x');
  final b = const Item('b2', 5, null);
  final c = const Item('c3', 3, 'yyy');

  test('combinators part: and/or/not match and encode', () {
    expect(
      ZorphyAnd([
        ZorphyEquals(ItemFields.id, 'a1'),
        ZorphyLessThan(ItemFields.qty, 9),
      ]).matches(a),
      isTrue,
    );
    expect(
      ZorphyAnd([
        ZorphyEquals(ItemFields.id, 'a1'),
        ZorphyLessThan(ItemFields.qty, 0),
      ]).matches(a),
      isFalse,
    );
    expect(
      ZorphyOr([
        ZorphyEquals(ItemFields.id, 'zz'),
        ZorphyGreaterThan(ItemFields.qty, 4),
      ]).matches(b),
      isTrue,
    );
    expect(ZorphyNot(ZorphyEquals(ItemFields.id, 'a1')).matches(b), isTrue);
    expect(ZorphyOr([ZorphyEquals(ItemFields.id, 'a1')]).toWire(), {
      'op': 'or',
      'filters': [
        {'field': '/id', 'op': 'eq', 'value': 'a1'},
      ],
    });
  });

  test('combinators part: ZorphyNested matches through a nested predicate', () {
    final itself = ZorphyField<dynamic, Object?>(
      name: 'itself',
      jsonKey: 'itself',
      pointer: '/',
      get: (v) => v,
      set: (inst, val) => val,
    );
    final nested = ItemFields.note.nested(
      ZorphyEquals<dynamic, Object?>(itself, 'yyy'),
    );
    expect(nested.matches(c), isTrue);
    expect(nested.toWire(), {
      'op': 'nested',
      'field': '/note',
      'filter': {'field': '/', 'op': 'eq', 'value': 'yyy'},
    });
    expect(nested.matches(b), isFalse); // null never matches
  });

  test('combinators part: ZorphySort orders and round-trips', () {
    final sort = ZorphySort(field: ItemFields.qty);
    expect(sort.sort([c, a, b]).map((i) => i.id).toList(), ['a1', 'c3', 'b2']);
    expect(sort.toWire(), {'field': '/qty', 'descending': false});
    final decoded = ZorphySort.fromWire<Item>({
      'field': '/qty',
      'descending': true,
      'nullsFirst': true,
    }, (pointer) => ItemFields.all.byPointer(pointer));
    expect(decoded.descending, isTrue);
    expect(decoded.nullsFirst, isTrue);
  });

  test('combinators part: ZorphySort.compare nulls and bool/mixed edges', () {
    // exactly-one-null must not early-return 0: the null-only and negated
    // mutants of the `valA == null && valB == null` guard are killed here.
    final nullSort = ZorphySort<Item>(field: ItemFields.note, nullsFirst: true);
    expect(nullSort.compare(b, a), -1); // b.note null, a.note 'x': null first
    expect(nullSort.compare(a, b), 1);
    // bool vs non-bool falls through to 0 (kills the `valB is bool` negation
    // mutants); equal bools compare equal and true orders after false
    // (kills the `!=` ternary mutant).
    final mixedSort = ZorphySort<Item>(field: ItemFields.mixed);
    expect(
      mixedSort.compare(
        const Item('t1', 1, null, true),
        const Item('i5', 3, null, 5),
      ),
      0,
    );
    expect(
      mixedSort.compare(
        const Item('t1', 1, null, true),
        const Item('t2', 2, null, true),
      ),
      0,
    );
    expect(
      mixedSort.compare(
        const Item('t1', 1, null, true),
        const Item('f1', 4, null, false),
      ),
      1,
    );
  });

  test(
    'combinators part: ZorphyKeySort compares components lexicographically',
    () {
      final keySort = ZorphyKeySort<Item>(
        components: [ItemFields.id, ItemFields.qty],
      );
      expect(keySort.sort([b, a, c]).map((i) => i.id).toList(), [
        'a1',
        'b2',
        'c3',
      ]);
      expect(
        keySort.compare(const Item('a1', 9, null), const Item('a1', 1, null)),
        greaterThan(0),
      );
      expect(
        keySort.compare(const Item('a1', 1, null), const Item('a1', 1, null)),
        0,
      );
    },
  );

  test(
    'combinators part: ZorphySort does not throw on mismatched Comparable',
    () {
      // int vs String are both Comparable but of incompatible runtime types:
      // the old inline compareTo threw a raw TypeError; now a tie (no crash).
      final mixedSort = ZorphySort<Item>(field: ItemFields.mixed);
      expect(
        mixedSort.compare(
          const Item('t1', 1, null, 5),
          const Item('s1', 2, null, 'str'),
        ),
        0,
      );
      expect(
        mixedSort.compare(
          const Item('s1', 2, null, 'str'),
          const Item('t1', 1, null, 5),
        ),
        0,
      );
    },
  );

  test(
    'combinators part: ZorphyKeySort does not throw on mismatched Comparable',
    () {
      final keySort = ZorphyKeySort<Item>(components: [ItemFields.mixed]);
      expect(
        keySort.compare(
          const Item('t1', 1, null, 5),
          const Item('s1', 2, null, 'str'),
        ),
        0,
      );
    },
  );

  test('combinators part: ZorphySort.fromWire rejects a non-bool descending/nullsFirst', () {
    expect(
      () => ZorphySort.fromWire<Item>({
        'field': '/qty',
        'descending': 'true',
      }, (pointer) => ItemFields.all.byPointer(pointer)),
      throwsFormatException,
    );
    expect(
      () => ZorphySort.fromWire<Item>({
        'field': '/qty',
        'nullsFirst': 1,
      }, (pointer) => ItemFields.all.byPointer(pointer)),
      throwsFormatException,
    );
    // absent/null still defaults (false) rather than throwing
    final defaulted = ZorphySort.fromWire<Item>({
      'field': '/qty',
    }, (pointer) => ItemFields.all.byPointer(pointer));
    expect(defaulted.descending, isFalse);
    expect(defaulted.nullsFirst, isFalse);
  });

  test('combinators part: ZorphyAnd/ZorphyOr snapshot their filters list', () {
    final andFilters = <ZorphyFilter<Item>>[ZorphyEquals(ItemFields.id, 'a1')];
    final and = ZorphyAnd(andFilters);
    andFilters.add(ZorphyEquals(ItemFields.id, 'nonexistent'));
    expect(
      and.matches(a),
      isTrue,
      reason: 'snapshot: the added filter is not in the and',
    );

    final orFilters = <ZorphyFilter<Item>>[
      ZorphyEquals(ItemFields.id, 'nonexistent'),
    ];
    final or = ZorphyOr(orFilters);
    orFilters.add(ZorphyEquals(ItemFields.id, 'a1'));
    expect(
      or.matches(a),
      isFalse,
      reason: 'snapshot: the added filter is not in the or',
    );
  });

  test('combinators part: ordering operators do not throw on mismatched Comparable', () {
    // _cmp: int vs String are Comparable but incomparable → no match, no TypeError.
    for (final f in <ZorphyFilter<Item>>[
      ZorphyLessThan(ItemFields.mixed, 'str'),
      ZorphyLessThanOrEqual(ItemFields.mixed, 'str'),
      ZorphyGreaterThan(ItemFields.mixed, 'str'),
      ZorphyGreaterThanOrEqual(ItemFields.mixed, 'str'),
    ]) {
      expect(
        f.matches(const Item('t1', 1, null, 5)),
        isFalse,
        reason: '${f.runtimeType} int vs String',
      );
    }
    // same-typed operands still order (no regression)
    expect(
      ZorphyLessThan(
        ItemFields.mixed,
        'str',
      ).matches(const Item('s1', 2, null, 'abc')),
      isTrue,
    );
    expect(
      ZorphyGreaterThan(
        ItemFields.mixed,
        'str',
      ).matches(const Item('s1', 2, null, 'zZ')),
      isTrue,
    );
  });

  test('combinators part: ZorphySort does not order distinct Enum types by .index (issue #1564)', () {
    final sort = ZorphySort<Item>(field: ItemFields.mixed);
    // different runtime types, different ordinals: must NOT order by .index
    // → tie (0), consistent with the mismatched-Comparable contract.
    expect(
      sort.compare(
        const Item('x1', 1, null, _Alpha.beta), // index 1
        const Item('x2', 2, null, _BGamma.gamma), // index 0
      ),
      0,
      reason:
          'cross-type enums must not be ordered by declaration index '
          '(issue #1564)',
    );
    // same-type enum still orders by declaration index (no over-fix).
    expect(
      sort.compare(
        const Item('y1', 1, null, _Alpha.alpha), // index 0
        const Item('y2', 2, null, _Alpha.beta), // index 1
      ),
      lessThan(0),
    );
    expect(
      sort.compare(
        const Item('z1', 1, null, _BGamma.gamma), // index 0
        const Item('z2', 2, null, _BGamma.delta), // index 1
      ),
      lessThan(0),
    );
  });

  test('combinators part: ZorphyKeySort does not order distinct Enum types by .index (issue #1564)', () {
    final keySort = ZorphyKeySort<Item>(components: [ItemFields.mixed]);
    expect(
      keySort.compare(
        const Item('x1', 1, null, _Alpha.beta), // index 1
        const Item('x2', 2, null, _BGamma.gamma), // index 0
      ),
      0,
      reason:
          'cross-type enums must not be ordered by declaration index '
          '(issue #1564)',
    );
    expect(
      keySort.compare(
        const Item('y1', 1, null, _Alpha.alpha), // index 0
        const Item('y2', 2, null, _Alpha.beta), // index 1
      ),
      lessThan(0),
    );
  });
}
