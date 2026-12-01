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

  const product = (id: 'p1', price: 9.99, note: null);
  const expensive = (id: 'p2', price: 149.0, note: 'gift');

  test('constructor metadata, accessors, and string form are exact', () {
    expect(id.name, 'id');
    expect(id.jsonKey, 'id');
    expect(id.pointer, '/id');
    expect(id.get(product), 'p1');
    expect(id.set(product, 'p9'), (id: 'p9', price: 9.99, note: null));
    expect(product.id, 'p1');
    expect(id.toString(), 'id(/id)');
  });

  test('asObject preserves metadata and typed writes through the erasure', () {
    final erased = price.asObject;
    expect(erased.name, 'price');
    expect(erased.jsonKey, 'price');
    expect(erased.pointer, '/price');
    expect(erased.get(product), 9.99);
    expect(erased.set(product, 49.9), (id: 'p1', price: 49.9, note: null));
    expect(
      () => erased.set(product, 'not-a-double'),
      throwsA(isA<TypeError>()),
    );
  });

  test('lens bridges the same pointer, getter, and immutable setter', () {
    final lens = price.lens;
    expect(lens.path, '/price');
    expect(lens.get(product), 9.99);
    expect(lens.set(product, 1.5), (id: 'p1', price: 1.5, note: null));
    expect(product.price, 9.99);
  });

  test('equality, inequality, and membership factories evaluate values', () {
    expect(id.equals('p1').matches(product), isTrue);
    expect(id.equals('p2').matches(product), isFalse);
    expect(id.notEquals('p2').matches(product), isTrue);
    expect(id.notEquals('p1').matches(product), isFalse);

    final values = ['p1', 'p3'];
    final filter = id.isIn(values);
    values.add('p2');
    expect(filter.matches(product), isTrue);
    expect(filter.matches(expensive), isFalse);
    expect(
      () => (filter as ZorphyIn<_Product, String>).values.add('p4'),
      throwsUnsupportedError,
    );
  });

  test('null and presence factories distinguish missing values', () {
    expect(note.isNull().matches(product), isTrue);
    expect(note.isNull().matches(expensive), isFalse);
    expect(note.isNotNull().matches(product), isFalse);
    expect(note.isNotNull().matches(expensive), isTrue);
  });

  test('comparable extension preserves all four ordering boundaries', () {
    expect(price.lessThan(100).matches(product), isTrue);
    expect(price.lessThan(100).matches(expensive), isFalse);
    expect(price.lessThanOrEqual(9.99).matches(product), isTrue);
    expect(price.lessThanOrEqual(9.98).matches(product), isFalse);
    expect(price.greaterThan(100).matches(expensive), isTrue);
    expect(price.greaterThan(100).matches(product), isFalse);
    expect(price.greaterThanOrEqual(149).matches(expensive), isTrue);
    expect(price.greaterThanOrEqual(150).matches(expensive), isFalse);
  });

  test(
    'string extension preserves contains case sensitivity and startsWith',
    () {
      expect(id.contains('p').matches(product), isTrue);
      expect(id.contains('P').matches(product), isFalse);
      expect(id.contains('P', caseSensitive: false).matches(product), isTrue);
      expect(id.startsWith('p1').matches(product), isTrue);
      expect(id.startsWith('p2').matches(product), isFalse);
    },
  );

  test('ascending and descending sorts retain their field and direction', () {
    const cheaper = (id: 'a', price: 1.0, note: null);
    const dearer = (id: 'b', price: 2.0, note: null);
    final ascending = price.asc();
    final descending = price.desc();

    expect(ascending.descending, isFalse);
    expect(descending.descending, isTrue);
    expect(ascending.field.pointer, '/price');
    expect(descending.field.pointer, '/price');
    expect(ascending.compare(cheaper, dearer), isNegative);
    expect(descending.compare(cheaper, dearer), isPositive);
  });

  test('nested predicates handle scalar, iterable, and null values', () {
    const adult = (profile: (age: 30), tags: ['admin', 'beta']);
    const child = (profile: (age: 8), tags: ['beta']);
    const empty = (profile: null, tags: null);
    final self = ZorphyField<dynamic, Object?>(
      name: 'self',
      jsonKey: 'self',
      pointer: '/',
      get: (value) => value,
      set: (value, next) => next,
    );

    final adults = profile.nested(age.greaterThan(18));
    expect(adults.matches(adult), isTrue);
    expect(adults.matches(child), isFalse);
    expect(adults.matches(empty), isFalse);

    final admins = tags.nested(ZorphyEquals<dynamic, Object?>(self, 'admin'));
    expect(admins.matches(adult), isTrue);
    expect(admins.matches(child), isFalse);
    expect(admins.matches(empty), isFalse);
  });

  test('byPointer returns the first exact match or null', () {
    final fields = [id.asObject, price.asObject, note.asObject];
    final duplicate = ZorphyField<_Product, String>(
      name: 'other',
      jsonKey: 'other',
      pointer: '/id',
      get: (product) => product.id,
      set: (product, value) =>
          (id: value, price: product.price, note: product.note),
    );

    expect(fields.byPointer('/id'), same(fields[0]));
    expect(fields.byPointer('/price'), same(fields[1]));
    expect(fields.byPointer('price'), isNull);
    expect(fields.byPointer('/missing'), isNull);
    expect([fields[0], duplicate].byPointer('/id'), same(fields[0]));
  });
}
