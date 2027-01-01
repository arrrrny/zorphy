// Query-decorator coverage: `@ZorphyFilter` predicates, `ZorphySort` and the
// `ZorphyField` bridge (pre-release hardening).
//
// These decorators are exported by `zorphy_annotation` and reachable from
// every generated `<Entity>Fields` descriptor, but no test referenced any of
// them before this file. The wire round-trip is pinned alongside `matches`
// because a remote predicate that silently decodes to the wrong operator is
// worse than one that throws.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

class _Product {
  const _Product({
    required this.price,
    required this.name,
    this.note,
    this.tags = const [],
  });

  final int price;
  final String name;
  final String? note;
  final List<String> tags;

  _Product copyWith({
    int? price,
    String? name,
    String? note,
    List<String>? tags,
  }) => _Product(
    price: price ?? this.price,
    name: name ?? this.name,
    note: note ?? this.note,
    tags: tags ?? this.tags,
  );
}

final _price = ZorphyField<_Product, int>(
  name: 'price',
  jsonKey: 'price',
  pointer: '/price',
  get: (p) => p.price,
  set: (p, v) => p.copyWith(price: v),
);

final _name = ZorphyField<_Product, String>(
  name: 'name',
  jsonKey: 'name',
  pointer: '/name',
  get: (p) => p.name,
  set: (p, v) => p.copyWith(name: v),
);

final _note = ZorphyField<_Product, String?>(
  name: 'note',
  jsonKey: 'note',
  pointer: '/note',
  get: (p) => p.note,
  set: (p, v) => p.copyWith(note: v),
);

final _tags = ZorphyField<_Product, List<String>>(
  name: 'tags',
  jsonKey: 'tags',
  pointer: '/tags',
  get: (p) => p.tags,
  set: (p, v) => p.copyWith(tags: v),
);

/// A `dynamic`-typed view of a field, the shape a nested inner predicate takes.
final _dynName = ZorphyField<dynamic, String>(
  name: 'name',
  jsonKey: 'name',
  pointer: '/name',
  get: (p) => p as String,
  set: (p, v) => v,
);

/// The heterogeneous registry a generated `<Entity>Fields.all` exposes.
final _all = <ZorphyField<_Product, Object?>>[
  _price.asObject,
  _name.asObject,
  _note.asObject,
  _tags.asObject,
];

ZorphyField<_Product, Object?>? _resolve(String pointer) {
  for (final field in _all) {
    if (field.pointer == pointer) return field;
  }
  return null;
}

ZorphyFilter<_Product> _decode(Map<String, dynamic> wire) =>
    ZorphyFilter.fromWire<_Product>(wire, _resolve);

const _cheap = _Product(price: 10, name: 'alpha');
const _pricey = _Product(price: 99, name: 'Beta', note: 'vip');

void main() {
  group('predicate matches', () {
    test('equals / notEquals', () {
      expect(_price.equals(10).matches(_cheap), isTrue);
      expect(_price.equals(10).matches(_pricey), isFalse);
      expect(_price.notEquals(10).matches(_pricey), isTrue);
    });

    test('isIn is snapshot and membership based', () {
      final filter = _price.isIn(<int>[10, 20]);
      expect(filter.matches(_cheap), isTrue);
      expect(filter.matches(_pricey), isFalse);
    });

    test('isNull / isNotNull on a nullable field', () {
      expect(_note.isNull().matches(_cheap), isTrue);
      expect(_note.isNotNull().matches(_cheap), isFalse);
      expect(_note.isNotNull().matches(_pricey), isTrue);
    });

    test('ordering bounds are inclusive where documented', () {
      expect(_price.lessThan(10).matches(_cheap), isFalse);
      expect(_price.lessThanOrEqual(10).matches(_cheap), isTrue);
      expect(_price.greaterThan(10).matches(_cheap), isFalse);
      expect(_price.greaterThanOrEqual(10).matches(_cheap), isTrue);
      expect(_price.greaterThan(10).matches(_pricey), isTrue);
    });

    test('contains honours caseSensitive both ways', () {
      expect(_name.contains('alp').matches(_cheap), isTrue);
      expect(_name.contains('alp').matches(_pricey), isFalse);
      expect(
        _name.contains('Bet', caseSensitive: false).matches(_pricey),
        isTrue,
      );
      expect(_name.startsWith('Bet').matches(_pricey), isTrue);
      expect(_name.startsWith('et').matches(_pricey), isFalse);
    });
  });

  group('combinators and their empty identities', () {
    test('and / or / not', () {
      final both = _price.greaterThan(1).and(_name.startsWith('al'));
      expect(both.matches(_cheap), isTrue);
      expect(both.matches(_pricey), isFalse);
      expect(
        _price.greaterThan(50).or(_name.startsWith('al')).matches(_cheap),
        isTrue,
      );
      expect(_price.greaterThan(50).not().matches(_cheap), isTrue);
    });

    test('an empty and matches everything, an empty or matches nothing', () {
      expect(ZorphyAnd<_Product>(const []).matches(_cheap), isTrue);
      expect(ZorphyOr<_Product>(const []).matches(_cheap), isFalse);
    });
  });

  group('nested predicates', () {
    final inner = ZorphyEquals<dynamic, String>(_dynName, 'x');

    test('a null nested value never matches', () {
      final filter = _note.nested(inner);
      expect(filter.matches(_cheap), isFalse);
    });

    test('an iterable matches when any element matches', () {
      final filter = _tags.nested(inner);
      expect(
        filter.matches(const _Product(price: 1, name: 'n', tags: ['y', 'x'])),
        isTrue,
      );
      expect(
        filter.matches(const _Product(price: 1, name: 'n', tags: ['y'])),
        isFalse,
      );
    });

    test('a scalar nested value matches directly', () {
      final filter = _name.nested(ZorphyStartsWith<dynamic>(_dynName, 'al'));
      expect(filter.matches(_cheap), isTrue);
      expect(filter.matches(_pricey), isFalse);
    });
  });

  group('wire round-trip', () {
    test('every leaf operator survives toWire/fromWire', () {
      final filters = <ZorphyFilter<_Product>>[
        _price.equals(10),
        _price.notEquals(10),
        _price.isIn(<int>[1, 2]),
        _note.isNull(),
        _note.isNotNull(),
        _price.lessThan(5),
        _price.lessThanOrEqual(5),
        _price.greaterThan(5),
        _price.greaterThanOrEqual(5),
        _name.contains('a'),
        _name.startsWith('a'),
      ];

      for (final filter in filters) {
        final wire = filter.toWire();
        final decoded = _decode(wire);
        expect(
          decoded.matches(_cheap),
          filter.matches(_cheap),
          reason: 'operator ${wire['op']} must round-trip',
        );
        expect(decoded.matches(_pricey), filter.matches(_pricey));
      }
    });

    test('a case-insensitive contains keeps its flag', () {
      final decoded = _decode(
        _name.contains('BET', caseSensitive: false).toWire(),
      );
      expect(decoded.matches(_pricey), isTrue);
    });

    test('and / or / not round-trip through their nested wire', () {
      final composite = _price.greaterThan(1).and(_name.startsWith('al')).not();
      final decoded = _decode(composite.toWire());
      expect(decoded.matches(_cheap), composite.matches(_cheap));
      expect(decoded.matches(_pricey), composite.matches(_pricey));
    });

    test('a nested filter needs resolveNested, then round-trips', () {
      final filter = _tags.nested(ZorphyEquals<dynamic, String>(_dynName, 'x'));
      final wire = filter.toWire();
      expect(
        () => _decode(wire),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('resolveNested'),
          ),
        ),
      );

      final decoded = ZorphyFilter.fromWire<_Product>(
        wire,
        _resolve,
        resolveNested: (nested) => ZorphyFilter.fromWire<dynamic>(
          nested,
          (pointer) => pointer == '/name' ? _dynName.asObject : null,
        ),
      );
      expect(
        decoded.matches(const _Product(price: 1, name: 'n', tags: ['x'])),
        isTrue,
      );
    });

    test('a malformed wire throws instead of matching nothing', () {
      expect(() => _decode({'op': 'gte'}), throwsA(isA<FormatException>()));
      expect(
        () => _decode({'op': 'eq', 'field': '/ghost', 'value': 1}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => _decode({'op': 'unknown', 'field': '/price'}),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => _decode({'op': 'in', 'field': '/price', 'value': 'nope'}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('sort and the field bridge', () {
    test('asc / desc carry the pointer and direction', () {
      expect(_price.asc().toWire(), {'field': '/price', 'descending': false});
      expect(_price.desc().toWire(), {'field': '/price', 'descending': true});
    });

    test('fromWire rebuilds a sort and rejects a missing field', () {
      final rebuilt = ZorphySort.fromWire<_Product>({
        'field': '/price',
        'descending': true,
      }, _resolve);
      expect(rebuilt.descending, isTrue);
      expect(rebuilt.field.pointer, '/price');
      expect(
        () => ZorphySort.fromWire<_Product>({'descending': true}, _resolve),
        throwsA(isA<FormatException>()),
      );
    });

    test('the lens bridge exposes the same pointer and accessors', () {
      final lens = _price.lens;
      expect(lens.path, '/price');
      expect(lens.get(_cheap), 10);
      expect(lens.set(_cheap, 11).price, 11);
    });

    test('asObject writes through, and rejects a mistyped value', () {
      final erased = _price.asObject;
      expect(erased.get(_cheap), 10);
      expect(erased.set(_cheap, 12).price, 12);
      expect(() => erased.set(_cheap, 'not-an-int'), throwsA(isA<TypeError>()));
    });
  });

  group('legacy Filter / Sort layer', () {
    test('always, Eq and Sort ordering with nulls', () {
      final field = ZorphyDescriptorField<_Product, int>(
        'price',
        (p) => p.price,
        (p, v) => p.copyWith(price: v as int),
      );
      expect(Filter.always<_Product>().matches(_cheap), isTrue);
      expect(Eq<_Product, int>(field, 10).matches(_cheap), isTrue);
      expect(Eq<_Product, int>(field, 11).matches(_cheap), isFalse);

      final nullable = ZorphyDescriptorField<_Product, Object?>(
        'note',
        (p) => p.note?.length,
        (p, v) => p,
      );
      final ascending = Sort<_Product>(nullable);
      final descending = Sort<_Product>(nullable, descending: true);
      expect(ascending.compare(_cheap, _pricey), lessThan(0));
      expect(descending.compare(_cheap, _pricey), greaterThan(0));
      expect(ascending.compare(_cheap, _cheap), 0);
    });
  });
}
