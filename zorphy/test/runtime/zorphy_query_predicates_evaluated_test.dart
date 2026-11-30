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
    'fromWire preserves caseSensitive false and defaults non-bool to true',
    () {
      final insensitive = build({
        'field': '/id',
        'op': 'contains',
        'value': 'P',
        'caseSensitive': false,
      });
      expect(insensitive.matches(product), isTrue);

      final defaulted = build({
        'field': '/id',
        'op': 'contains',
        'value': 'P',
        'caseSensitive': 'false',
      });
      expect(defaulted.matches(product), isFalse);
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
    expect(
      ZorphySort.fromWire<_Product>(const {
        'field': '/price',
        'descending': 'true',
      }, fields.byPointer).descending,
      isFalse,
    );
  });
}

const _identity = ZorphyField<dynamic, Object?>(
  name: 'identity',
  jsonKey: 'identity',
  pointer: '/',
  get: _self,
  set: _selfSet,
);

dynamic _self(dynamic value) => value;

dynamic _selfSet(dynamic root, dynamic value) => value;
