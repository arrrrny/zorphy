import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

typedef _Product = ({String id, double price, String? note});
typedef _Profile = ({int age});
typedef _User = ({_Profile? profile, List<String>? tags});

void main() {
  final id = ZorphyField<_Product, String>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: (product) => product.id,
    set: (product, value) =>
        (id: value, price: product.price, note: product.note),
  );
  final price = ZorphyField<_Product, double>(
    name: 'price',
    jsonKey: 'price',
    pointer: '/price',
    get: (product) => product.price,
    set: (product, value) => (id: product.id, price: value, note: product.note),
  );
  final note = ZorphyField<_Product, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: (product) => product.note,
    set: (product, value) =>
        (id: product.id, price: product.price, note: value),
  );
  final profile = ZorphyField<_User, _Profile?>(
    name: 'profile',
    jsonKey: 'profile',
    pointer: '/profile',
    get: (user) => user.profile,
    set: (user, value) => (profile: value, tags: user.tags),
  );
  final tags = ZorphyField<_User, List<String>?>(
    name: 'tags',
    jsonKey: 'tags',
    pointer: '/tags',
    get: (user) => user.tags,
    set: (user, value) => (profile: user.profile, tags: value),
  );
  final age = ZorphyField<_Profile, int>(
    name: 'age',
    jsonKey: 'age',
    pointer: '/age',
    get: (value) => value.age,
    set: (value, next) => (age: next),
  );
  final bad = ZorphyField<_Product, Object?>(
    name: 'bad',
    jsonKey: 'bad',
    pointer: '/bad',
    get: (_) => throw StateError('bad getter'),
    set: (product, _) => product,
  );
  final fields = [id.asObject, price.asObject, note.asObject];

  const product = (id: 'p1', price: 9.99, note: null);
  const expensive = (id: 'p2', price: 149.0, note: 'gift');
  const adult = (profile: (age: 30), tags: ['admin', 'beta']);
  const child = (profile: (age: 8), tags: ['beta']);
  const empty = (profile: null, tags: null);

  ZorphyFilter<_Product> build(
    Map<String, dynamic> wire, {
    ZorphyFilter<dynamic> Function(Map<String, dynamic>)? resolveNested,
  }) => ZorphyFilter.fromWire<_Product>(
    wire,
    fields.byPointer,
    resolveNested: resolveNested,
  );

  test('scalar predicates preserve matching and exact wire maps', () {
    final cases =
        <({ZorphyFilter<_Product> filter, Map<String, dynamic> wire})>[
          (
            filter: id.equals('p1'),
            wire: {'field': '/id', 'op': 'eq', 'value': 'p1'},
          ),
          (
            filter: id.notEquals('p1'),
            wire: {'field': '/id', 'op': 'neq', 'value': 'p1'},
          ),
          (
            filter: id.isIn(['p1', 'p9']),
            wire: {
              'field': '/id',
              'op': 'in',
              'value': ['p1', 'p9'],
            },
          ),
          (filter: note.isNull(), wire: {'field': '/note', 'op': 'isNull'}),
          (
            filter: note.isNotNull(),
            wire: {'field': '/note', 'op': 'isNotNull'},
          ),
          (
            filter: price.lessThan(10),
            wire: {'field': '/price', 'op': 'lt', 'value': 10},
          ),
          (
            filter: price.lessThanOrEqual(9.99),
            wire: {'field': '/price', 'op': 'lte', 'value': 9.99},
          ),
          (
            filter: price.greaterThan(9),
            wire: {'field': '/price', 'op': 'gt', 'value': 9},
          ),
          (
            filter: price.greaterThanOrEqual(9.99),
            wire: {'field': '/price', 'op': 'gte', 'value': 9.99},
          ),
          (
            filter: id.contains('p'),
            wire: {'field': '/id', 'op': 'contains', 'value': 'p'},
          ),
          (
            filter: id.startsWith('p'),
            wire: {'field': '/id', 'op': 'startsWith', 'value': 'p'},
          ),
        ];

    for (final entry in cases) {
      expect(entry.filter.toWire(), entry.wire);
      final restored = build(entry.wire);
      expect(restored.matches(product), entry.filter.matches(product));
      expect(restored.matches(expensive), entry.filter.matches(expensive));
    }

    expect(id.equals('p1').matches(product), isTrue);
    expect(id.equals('p2').matches(product), isFalse);
    expect(id.notEquals('p1').matches(product), isFalse);
    expect(id.notEquals('p2').matches(product), isTrue);
    expect(id.isIn(['p1', 'p9']).matches(product), isTrue);
    expect(id.isIn(['p2']).matches(product), isFalse);
    expect(note.isNull().matches(product), isTrue);
    expect(note.isNull().matches(expensive), isFalse);
    expect(note.isNotNull().matches(product), isFalse);
    expect(note.isNotNull().matches(expensive), isTrue);
  });

  test('comparable predicates preserve inclusive and exclusive boundaries', () {
    expect(price.lessThan(9.99).matches(product), isFalse);
    expect(price.lessThan(10).matches(product), isTrue);
    expect(price.lessThanOrEqual(9.99).matches(product), isTrue);
    expect(price.lessThanOrEqual(10).matches(product), isTrue);
    expect(price.lessThanOrEqual(9.98).matches(product), isFalse);
    expect(price.greaterThan(9.99).matches(product), isFalse);
    expect(price.greaterThan(9).matches(product), isTrue);
    expect(price.greaterThanOrEqual(9.99).matches(product), isTrue);
    expect(price.greaterThanOrEqual(9).matches(product), isTrue);
    expect(price.greaterThanOrEqual(10).matches(product), isFalse);
  });

  test('contains preserves case option and startsWith rejects non-strings', () {
    expect(id.contains('P').matches(product), isFalse);
    expect(id.contains('P', caseSensitive: false).matches(product), isTrue);
    expect(id.contains('P', caseSensitive: false).toWire(), {
      'field': '/id',
      'op': 'contains',
      'value': 'P',
      'caseSensitive': false,
    });
    expect(id.startsWith('p1').matches(product), isTrue);
    expect(id.startsWith('p2').matches(product), isFalse);
    expect(
      ZorphyContains<_Product>(note.asObject, 'gift').matches(expensive),
      isTrue,
    );
    expect(
      ZorphyContains<_Product>(note.asObject, 'gift').matches(product),
      isFalse,
    );
  });

  test('and, or, and not preserve logic, wire shape, and empty identities', () {
    final yes = id.equals('p1');
    final no = id.equals('p2');
    final and = yes.and(price.greaterThan(0));
    final or = no.or(yes);
    final not = yes.not();

    expect(and.toWire(), {
      'op': 'and',
      'filters': [yes.toWire(), price.greaterThan(0).toWire()],
    });
    expect(and.matches(product), isTrue);
    expect(yes.and(no).matches(product), isFalse);
    expect(or.toWire(), {
      'op': 'or',
      'filters': [no.toWire(), yes.toWire()],
    });
    expect(or.matches(product), isTrue);
    expect(no.or(price.lessThan(0)).matches(product), isFalse);
    expect(not.toWire(), {'op': 'not', 'filter': yes.toWire()});
    expect(not.matches(product), isFalse);
    expect(not.matches(expensive), isTrue);
    expect(ZorphyAnd<_Product>([]).matches(product), isTrue);
    expect(ZorphyOr<_Product>([]).matches(product), isFalse);
  });

  test('and and or short-circuit before a throwing getter', () {
    final yes = id.equals('p1');
    final no = id.equals('p2');
    final boom = ZorphyEquals<_Product, Object?>(bad, 'x');

    expect(yes.and(no).matches(product), isFalse);
    expect(no.or(yes).matches(product), isTrue);
    expect(
      () => ZorphyAnd<_Product>([no, boom]).matches(product),
      returnsNormally,
    );
    expect(
      () => ZorphyOr<_Product>([yes, boom]).matches(product),
      returnsNormally,
    );
    expect(
      () => ZorphyAnd<_Product>([yes, boom]).matches(product),
      throwsStateError,
    );
    expect(
      () => ZorphyOr<_Product>([no, boom]).matches(product),
      throwsStateError,
    );
  });

  test(
    'nested predicates handle scalar, iterable, null, and wire round-trip',
    () {
      final adults = profile.nested(age.greaterThan(18));
      final admins = tags.nested(
        const ZorphyEquals<dynamic, Object?>(_identity, 'admin'),
      );

      expect(adults.matches(adult), isTrue);
      expect(adults.matches(child), isFalse);
      expect(adults.matches(empty), isFalse);
      expect(admins.matches(adult), isTrue);
      expect(admins.matches(child), isFalse);
      expect(admins.matches(empty), isFalse);
      expect(adults.toWire(), {
        'op': 'nested',
        'field': '/profile',
        'filter': {'field': '/age', 'op': 'gt', 'value': 18},
      });

      final restored = ZorphyFilter.fromWire<_User>(
        adults.toWire(),
        (pointer) => switch (pointer) {
          '/profile' => profile.asObject,
          '/tags' => tags.asObject,
          _ => null,
        },
        resolveNested: (wire) => ZorphyFilter.fromWire<_Profile>(
          wire,
          (pointer) => pointer == '/age' ? age.asObject : null,
        ),
      );
      expect(restored.matches(adult), isTrue);
      expect(restored.matches(child), isFalse);
      expect(restored.matches(empty), isFalse);
    },
  );

  test('fromWire rejects malformed filters instead of coercing', () {
    final malformed = <Map<String, dynamic>>[
      {'field': '/id', 'op': 'wat', 'value': 1},
      {'op': 'eq', 'value': 'p1'},
      {'field': '/missing', 'op': 'eq', 'value': 'p1'},
      {'field': '/id', 'op': 'in', 'value': 'p1'},
      {'field': '/id', 'op': 'contains', 'value': 42},
      {'field': '/id', 'op': 'startsWith', 'value': 42},
      {'op': 'nested', 'field': '/note', 'filter': 'not-a-map'},
      {
        'op': 'nested',
        'field': '/note',
        'filter': {'field': '/', 'op': 'eq', 'value': 'x'},
      },
      {'op': 'and', 'filters': 'not-a-list'},
      {'op': 'or', 'filters': 'not-a-list'},
      {'op': 'not', 'filter': 'not-a-map'},
    ];

    for (final wire in malformed) {
      expect(() => build(wire), throwsFormatException, reason: '$wire');
    }
  });

  test(
    'fromWire preserves caseSensitive false and rejects a non-bool flag',
    () {
      final insensitive = build({
        'field': '/id',
        'op': 'contains',
        'value': 'P',
        'caseSensitive': false,
      });
      expect(insensitive.matches(product), isTrue);

      // issue #1444: a non-bool flag is rejected, not defaulted.
      expect(
        () => build({
          'field': '/id',
          'op': 'contains',
          'value': 'P',
          'caseSensitive': 'false',
        }),
        throwsFormatException,
      );
    },
  );

  test('sort compares values, keeps nulls last, and does not mutate input', () {
    const cheaper = (id: 'a', price: 1.0, note: null);
    const dearer = (id: 'b', price: 2.0, note: null);
    const noNote = (id: 'c', price: 3.0, note: null);
    const withNote = (id: 'd', price: 0.0, note: 'x');
    final ascending = price.asc();
    final descending = price.desc();

    expect(ascending.toWire(), {'field': '/price', 'descending': false});
    expect(descending.toWire(), {'field': '/price', 'descending': true});
    expect(ascending.compare(cheaper, dearer), isNegative);
    expect(descending.compare(cheaper, dearer), isPositive);
    expect(ascending.compare(cheaper, cheaper), 0);
    expect(note.asc().compare(noNote, withNote), isPositive);
    expect(note.desc().compare(noNote, withNote), isPositive);
    expect(note.asc().compare(noNote, noNote), 0);

    final items = [dearer, cheaper];
    final sorted = ascending.sort(items);
    expect(sorted, [cheaper, dearer]);
    expect(items, [dearer, cheaper]);
    expect(identical(sorted, items), isFalse);
  });

  test('sort fromWire preserves direction and rejects malformed pointers', () {
    for (final source in [price.asc(), price.desc()]) {
      final restored = ZorphySort.fromWire<_Product>(
        source.toWire(),
        fields.byPointer,
      );
      expect(restored.descending, source.descending);
      expect(restored.field.pointer, '/price');
    }

    expect(
      () => ZorphySort.fromWire<_Product>(const {
        'descending': true,
      }, fields.byPointer),
      throwsFormatException,
    );
    expect(
      () =>
          ZorphySort.fromWire<_Product>(const {'field': 42}, fields.byPointer),
      throwsFormatException,
    );
    expect(
      () => ZorphySort.fromWire<_Product>(const {
        'field': '/missing',
      }, fields.byPointer),
      throwsFormatException,
    );
    // issue #1444: a non-bool flag is rejected, not defaulted.
    expect(
      () => ZorphySort.fromWire<_Product>(const {
        'field': '/price',
        'descending': 'true',
      }, fields.byPointer),
      throwsFormatException,
    );
  });

  // Issue #845 — the complete family per scalar field kind. This suite is the
  // mutation sweep's kill set (`scripts/mutation_test_command.sh` runs
  // `test/runtime`), so every branch the family adds is asserted here, not
  // only in the annotation package's paired test.
  test('issue #845 — oneOf and inRange over the scalar kind matrix', () {
    final sellerId = _listingField<String>(
      'sellerId',
      (l) => l.sellerId,
      (l, v) => _copyListing(l, sellerId: v),
    );
    final price = _listingField<double>(
      'price',
      (l) => l.price,
      (l, v) => _copyListing(l, price: v),
    );
    final status = _listingField<_Status>(
      'status',
      (l) => l.status,
      (l, v) => _copyListing(l, status: v),
    );
    final refreshedAtMillis = _listingField<int>(
      'lastRefreshedAtMillis',
      (l) => l.lastRefreshedAtMillis,
      (l, v) => _copyListing(l, lastRefreshedAtMillis: v),
    );

    final live = status.oneOf({_Status.live, _Status.archived});
    expect(live.matches(_listing(status: _Status.draft)), isFalse);
    expect(live.matches(_listing(status: _Status.live)), isTrue);
    expect(live.matches(_listing(status: _Status.archived)), isTrue);
    expect(sellerId.oneOf({'s1'}).matches(_listing(sellerId: 's1')), isTrue);
    expect(sellerId.oneOf({'s1'}).matches(_listing(sellerId: 's2')), isFalse);
    expect(status.oneOf({_Status.archived}).toWire(), {
      'field': '/status',
      'op': 'in',
      'value': [_Status.archived],
    });

    final midRange = price.inRange(10.0, 20.0);
    expect(midRange.matches(_listing(price: 10.0)), isTrue);
    expect(midRange.matches(_listing(price: 15.0)), isTrue);
    expect(midRange.matches(_listing(price: 20.0)), isTrue);
    expect(midRange.matches(_listing(price: 9.99)), isFalse);
    expect(midRange.matches(_listing(price: 20.01)), isFalse);
    expect(midRange.toWire(), {
      'op': 'and',
      'filters': [
        {'field': '/price', 'op': 'gte', 'value': 10.0},
        {'field': '/price', 'op': 'lte', 'value': 20.0},
      ],
    });

    const now = 1_700_000_100_000;
    final due = refreshedAtMillis.inRange(0, now);
    expect(due.matches(_listing(lastRefreshedAtMillis: 0)), isTrue);
    expect(due.matches(_listing(lastRefreshedAtMillis: now)), isTrue);
    expect(due.matches(_listing(lastRefreshedAtMillis: now + 1)), isFalse);
  });

  test('issue #845 — bool only() and the issue-named comparable spellings', () {
    final active = _listingField<bool>(
      'active',
      (l) => l.active,
      (l, v) => _copyListing(l, active: v),
    );
    final price = _listingField<double>(
      'price',
      (l) => l.price,
      (l, v) => _copyListing(l, price: v),
    );
    final sku = _listingField<int>(
      'sku',
      (l) => l.sku,
      (l, v) => _copyListing(l, sku: v),
    );

    expect(active.only(true).matches(_listing(active: true)), isTrue);
    expect(active.only(true).matches(_listing(active: false)), isFalse);
    expect(active.only(false).matches(_listing(active: false)), isTrue);
    expect(active.only(false).matches(_listing(active: true)), isFalse);
    expect(active.only(false).toWire(), {
      'field': '/active',
      'op': 'eq',
      'value': false,
    });

    expect(price.lessOrEqual(15.0).matches(_listing(price: 15.0)), isTrue);
    expect(price.lessOrEqual(15.0).matches(_listing(price: 15.01)), isFalse);
    expect(price.greaterOrEqual(15.0).matches(_listing(price: 15.0)), isTrue);
    expect(price.greaterOrEqual(15.0).matches(_listing(price: 14.99)), isFalse);
    expect(sku.lessOrEqual(7).matches(_listing(sku: 7)), isTrue);
    expect(sku.greaterOrEqual(8).matches(_listing(sku: 7)), isFalse);
  });

  test('issue #845 — a null value never satisfies an ordering predicate', () {
    final note = _listingField<String?>(
      'note',
      (l) => l.note,
      (l, v) => _copyListing(l, note: v),
    );
    final rank = _listingField<int?>(
      'rank',
      (l) => l.rank,
      (l, v) => _copyListing(l, rank: v),
    );
    final unbounded = _listing();

    for (final filter in <ZorphyFilter<_Listing>>[
      rank.lessThan(10),
      rank.lessThanOrEqual(10),
      rank.greaterThan(-10),
      rank.greaterThanOrEqual(-10),
      rank.lessOrEqual(10),
      rank.greaterOrEqual(-10),
      rank.inRange(-100, 100),
      note.lessThanOrEqual('zzz'),
      note.greaterThanOrEqual(''),
    ]) {
      expect(
        filter.matches(unbounded),
        isFalse,
        reason: 'a null value matched ${filter.toWire()}',
      );
    }

    // A present value still matches — the null handling is not over-tightened.
    expect(rank.lessThan(10).matches(_listing(rank: 3)), isTrue);
    expect(rank.lessOrEqual(3).matches(_listing(rank: 3)), isTrue);
    expect(rank.lessOrEqual(2).matches(_listing(rank: 3)), isFalse);
    expect(rank.greaterThan(10).matches(_listing(rank: 40)), isTrue);
    expect(rank.greaterOrEqual(40).matches(_listing(rank: 40)), isTrue);
    expect(rank.greaterOrEqual(41).matches(_listing(rank: 40)), isFalse);
    expect(note.lessThan('m').matches(_listing(note: 'abc')), isTrue);
    expect(note.lessThan('m').matches(_listing(note: 'xyz')), isFalse);

    final ranged = rank.inRange(10, 20);
    expect(ranged.matches(_listing(rank: 10)), isTrue);
    expect(ranged.matches(_listing(rank: 15)), isTrue);
    expect(ranged.matches(_listing(rank: 20)), isTrue);
    expect(ranged.matches(_listing(rank: 9)), isFalse);
    expect(ranged.matches(_listing(rank: 21)), isFalse);
    expect(ranged.matches(_listing()), isFalse);
  });

  test('issue #845 — sort states null placement instead of implying it', () {
    final note = _listingField<String?>(
      'note',
      (l) => l.note,
      (l, v) => _copyListing(l, note: v),
    );
    const noNote = (
      sellerId: 's1',
      sku: 7,
      price: 15.0,
      active: true,
      status: _Status.draft,
      lastRefreshedAtMillis: 0,
      note: null,
      rank: null,
    );
    const aNote = (
      sellerId: 's1',
      sku: 7,
      price: 15.0,
      active: true,
      status: _Status.draft,
      lastRefreshedAtMillis: 0,
      note: 'a',
      rank: null,
    );

    expect(note.asc().toWire(), {'field': '/note', 'descending': false});
    expect(note.asc().nullsFirst, isFalse);
    expect(note.asc().compare(noNote, aNote), isPositive);
    expect(note.desc().compare(noNote, aNote), isPositive);
    expect(note.asc().compare(noNote, noNote), 0);
    expect(note.desc().compare(noNote, noNote), 0);

    expect(note.asc(nullsFirst: true).toWire(), {
      'field': '/note',
      'descending': false,
      'nullsFirst': true,
    });
    expect(note.asc(nullsFirst: true).compare(noNote, aNote), isNegative);
    expect(note.asc(nullsFirst: true).compare(aNote, noNote), isPositive);
    expect(note.desc(nullsFirst: true).compare(noNote, aNote), isNegative);
    expect(note.desc(nullsFirst: true).compare(aNote, noNote), isPositive);
    expect(note.asc(nullsFirst: true).compare(noNote, noNote), 0);
    expect(note.desc(nullsFirst: true).descending, isTrue);

    final restored = ZorphySort.fromWire<_Listing>({
      'field': '/note',
      'descending': false,
      'nullsFirst': true,
    }, [note.asObject].byPointer);
    expect(restored.nullsFirst, isTrue);
    expect(restored.compare(noNote, aNote), isNegative);
    expect(
      ZorphySort.fromWire<_Listing>({
        'field': '/note',
        'descending': false,
      }, [note.asObject].byPointer).nullsFirst,
      isFalse,
    );
    // issue #1444: a non-bool flag is rejected, not defaulted.
    expect(
      () => ZorphySort.fromWire<_Listing>({
        'field': '/note',
        'descending': false,
        'nullsFirst': 'true',
      }, [note.asObject].byPointer),
      throwsFormatException,
    );
  });

  test('issue #845 — enum and bool fields actually order', () {
    final status = _listingField<_Status>(
      'status',
      (l) => l.status,
      (l, v) => _copyListing(l, status: v),
    );
    final active = _listingField<bool>(
      'active',
      (l) => l.active,
      (l, v) => _copyListing(l, active: v),
    );

    final draft = _listing(status: _Status.draft);
    final live = _listing(status: _Status.live);
    final archived = _listing(status: _Status.archived);
    expect(status.asc().compare(draft, live), isNegative);
    expect(status.asc().compare(live, archived), isNegative);
    expect(status.asc().compare(archived, draft), isPositive);
    expect(status.asc().compare(live, live), 0);
    expect(status.desc().compare(draft, live), isPositive);
    expect(status.desc().compare(archived, draft), isNegative);
    expect(status.asc().sort([archived, draft, live]).map((l) => l.status), [
      _Status.draft,
      _Status.live,
      _Status.archived,
    ]);

    final off = _listing(active: false);
    final on = _listing(active: true);
    expect(active.asc().compare(off, on), isNegative);
    expect(active.asc().compare(on, off), isPositive);
    expect(active.asc().compare(on, on), 0);
    expect(active.desc().compare(off, on), isPositive);
    expect(active.desc().compare(on, off), isNegative);
    expect(active.asc().sort([on, off]).map((l) => l.active), [false, true]);
  });
}

/// Issue #845's kind matrix: every scalar kind the filter/sort family covers,
/// including the two nullable scalars and the `…Millis` temporal int.
enum _Status { draft, live, archived }

typedef _Listing = ({
  String sellerId,
  int sku,
  double price,
  bool active,
  _Status status,
  int lastRefreshedAtMillis,
  String? note,
  int? rank,
});

_Listing _listing({
  String sellerId = 's1',
  int sku = 7,
  double price = 15.0,
  bool active = true,
  _Status status = _Status.live,
  int lastRefreshedAtMillis = 1_700_000_000_000,
  String? note,
  int? rank,
}) => (
  sellerId: sellerId,
  sku: sku,
  price: price,
  active: active,
  status: status,
  lastRefreshedAtMillis: lastRefreshedAtMillis,
  note: note,
  rank: rank,
);

// A nullable field is cleared by passing an explicit `null`, so the nullable
// parameters use a sentinel default instead of `T? = null` (which `??` would
// read as "keep the old value").
const Object _unset = Object();

_Listing _copyListing(
  _Listing source, {
  String? sellerId,
  int? sku,
  double? price,
  bool? active,
  _Status? status,
  int? lastRefreshedAtMillis,
  Object? note = _unset,
  Object? rank = _unset,
}) => (
  sellerId: sellerId ?? source.sellerId,
  sku: sku ?? source.sku,
  price: price ?? source.price,
  active: active ?? source.active,
  status: status ?? source.status,
  lastRefreshedAtMillis: lastRefreshedAtMillis ?? source.lastRefreshedAtMillis,
  note: identical(note, _unset) ? source.note : note as String?,
  rank: identical(rank, _unset) ? source.rank : rank as int?,
);

ZorphyField<_Listing, V> _listingField<V>(
  String name,
  V Function(_Listing) get,
  _Listing Function(_Listing, V) set,
) => ZorphyField<_Listing, V>(
  name: name,
  jsonKey: name,
  pointer: '/$name',
  get: get,
  set: set,
);

const _identity = ZorphyField<dynamic, Object?>(
  name: 'identity',
  jsonKey: 'identity',
  pointer: '/',
  get: _self,
  set: _selfSet,
);

dynamic _self(dynamic value) => value;

dynamic _selfSet(dynamic root, dynamic value) => value;
