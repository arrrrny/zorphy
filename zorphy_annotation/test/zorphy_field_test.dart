import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// Hand-written mirror of what the generator emits for a two-field entity
// (`id: String`, `price: double`) — issue #247.
final class Product {
  final String id;
  final double price;
  final String? note;

  const Product(this.id, this.price, [this.note]);

  Product copyWith({String? id, double? price, Object? note = _unset}) =>
      Product(
        id ?? this.id,
        price ?? this.price,
        identical(note, _unset) ? this.note : note as String?,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Product && other.id == id && other.price == price;

  @override
  int get hashCode => Object.hash(id, price);
}

const _unset = Object();

final class ProductFields {
  const ProductFields();

  static const id = ZorphyField<Product, String>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: _getId,
    set: _setId,
  );

  static const price = ZorphyField<Product, double>(
    name: 'price',
    jsonKey: 'price',
    pointer: '/price',
    get: _getPrice,
    set: _setPrice,
  );

  static const note = ZorphyField<Product, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: _getNote,
    set: _setNote,
  );

  // Mirrors the generator (zorphy#301): erased entries, so `.set` is
  // callable from the `Object?`-typed slot; `final` because `asObject`
  // is a getter; unmodifiable so no caller can drop an entry and break
  // a later `byPointer` lookup (review finding).
  static final List<ZorphyField<Product, Object?>> all = List.unmodifiable([
    id.asObject,
    price.asObject,
    note.asObject,
  ]);

  static String _getId(Product instance) => instance.id;
  static Product _setId(Product instance, String value) =>
      instance.copyWith(id: value);

  static double _getPrice(Product instance) => instance.price;
  static Product _setPrice(Product instance, double value) =>
      instance.copyWith(price: value);

  static String? _getNote(Product instance) => instance.note;
  static Product _setNote(Product instance, Object? value) =>
      instance.copyWith(note: value);
}

// Issue #845's kind matrix: one fixture carrying every scalar kind the
// filter/sort family must cover — `String`, `int`, `double`, `bool`, an
// enum, a `…Millis` temporal int, and the two nullable scalars (`String?`,
// `int?`) the issue names. The field surface below mirrors what the
// generator emits for it (one `static const ZorphyField` per payload field,
// the `all` registry, and the private get/set tear-offs).
enum ListingStatus { draft, live, archived }

final class Listing {
  final String sellerId;
  final int sku;
  final double price;
  final bool active;
  final ListingStatus status;

  /// Temporal millis: an `int` epoch-millisecond instant, not a plain number
  /// (the issue's `int …Millis` kind).
  final int lastRefreshedAtMillis;
  final String? note;
  final int? rank;

  const Listing({
    required this.sellerId,
    required this.sku,
    required this.price,
    this.active = true,
    this.status = ListingStatus.draft,
    this.lastRefreshedAtMillis = 0,
    this.note,
    this.rank,
  });

  Listing copyWith({
    String? sellerId,
    int? sku,
    double? price,
    bool? active,
    ListingStatus? status,
    int? lastRefreshedAtMillis,
    Object? note = _unset,
    Object? rank = _unset,
  }) => Listing(
    sellerId: sellerId ?? this.sellerId,
    sku: sku ?? this.sku,
    price: price ?? this.price,
    active: active ?? this.active,
    status: status ?? this.status,
    lastRefreshedAtMillis: lastRefreshedAtMillis ?? this.lastRefreshedAtMillis,
    note: identical(note, _unset) ? this.note : note as String?,
    rank: identical(rank, _unset) ? this.rank : rank as int?,
  );

  @override
  String toString() =>
      'Listing($sellerId/$sku, $price, active: $active, $status, '
      'refreshed: $lastRefreshedAtMillis, note: $note, rank: $rank)';
}

final class ListingFields {
  const ListingFields();

  static const sellerId = ZorphyField<Listing, String>(
    name: 'sellerId',
    jsonKey: 'sellerId',
    pointer: '/sellerId',
    get: _getSellerId,
    set: _setSellerId,
  );

  static const sku = ZorphyField<Listing, int>(
    name: 'sku',
    jsonKey: 'sku',
    pointer: '/sku',
    get: _getSku,
    set: _setSku,
  );

  static const price = ZorphyField<Listing, double>(
    name: 'price',
    jsonKey: 'price',
    pointer: '/price',
    get: _getPrice,
    set: _setPrice,
  );

  static const active = ZorphyField<Listing, bool>(
    name: 'active',
    jsonKey: 'active',
    pointer: '/active',
    get: _getActive,
    set: _setActive,
  );

  static const status = ZorphyField<Listing, ListingStatus>(
    name: 'status',
    jsonKey: 'status',
    pointer: '/status',
    get: _getStatus,
    set: _setStatus,
  );

  static const lastRefreshedAtMillis = ZorphyField<Listing, int>(
    name: 'lastRefreshedAtMillis',
    jsonKey: 'lastRefreshedAtMillis',
    pointer: '/lastRefreshedAtMillis',
    get: _getLastRefreshedAtMillis,
    set: _setLastRefreshedAtMillis,
  );

  static const note = ZorphyField<Listing, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: _getNote,
    set: _setNote,
  );

  static const rank = ZorphyField<Listing, int?>(
    name: 'rank',
    jsonKey: 'rank',
    pointer: '/rank',
    get: _getRank,
    set: _setRank,
  );

  static final List<ZorphyField<Listing, Object?>> all = List.unmodifiable([
    sellerId.asObject,
    sku.asObject,
    price.asObject,
    active.asObject,
    status.asObject,
    lastRefreshedAtMillis.asObject,
    note.asObject,
    rank.asObject,
  ]);

  static String _getSellerId(Listing instance) => instance.sellerId;
  static Listing _setSellerId(Listing instance, String value) =>
      instance.copyWith(sellerId: value);

  static int _getSku(Listing instance) => instance.sku;
  static Listing _setSku(Listing instance, int value) =>
      instance.copyWith(sku: value);

  static double _getPrice(Listing instance) => instance.price;
  static Listing _setPrice(Listing instance, double value) =>
      instance.copyWith(price: value);

  static bool _getActive(Listing instance) => instance.active;
  static Listing _setActive(Listing instance, bool value) =>
      instance.copyWith(active: value);

  static ListingStatus _getStatus(Listing instance) => instance.status;
  static Listing _setStatus(Listing instance, ListingStatus value) =>
      instance.copyWith(status: value);

  static int _getLastRefreshedAtMillis(Listing instance) =>
      instance.lastRefreshedAtMillis;
  static Listing _setLastRefreshedAtMillis(Listing instance, int value) =>
      instance.copyWith(lastRefreshedAtMillis: value);

  static String? _getNote(Listing instance) => instance.note;
  static Listing _setNote(Listing instance, String? value) =>
      instance.copyWith(note: value);

  static int? _getRank(Listing instance) => instance.rank;
  static Listing _setRank(Listing instance, int? value) =>
      instance.copyWith(rank: value);
}

void main() {
  const p = Product('p1', 9.99);
  const expensive = Product('p2', 149.0, 'gift');

  group('ZorphyField get/set', () {
    test('get reads the field', () {
      expect(ProductFields.id.get(p), 'p1');
      expect(ProductFields.price.get(p), 9.99);
      expect(ProductFields.note.get(expensive), 'gift');
    });

    test('set returns a new root with only that field replaced', () {
      final updated = ProductFields.price.set(p, 49.9);
      expect(updated.price, 49.9);
      expect(updated.id, 'p1');
      // Immutability: the original root is untouched.
      expect(p.price, 9.99);
    });

    test('set clears a nullable field with null', () {
      final cleared = ProductFields.note.set(expensive, null);
      expect(cleared.note, isNull);
      expect(cleared.id, 'p2');
    });

    // zorphy#301: a typed `ZorphyField<T, V>` is NOT a `ZorphyField<T,
    // Object?>` (`set` is contravariant in V), and Dart defers that check to
    // the first `.set` read — so the registry must hold erased entries.
    group('asObject (value-type erasure)', () {
      test('set is callable through the Object?-typed registry', () {
        final ZorphyField<Product, Object?> id = ProductFields.all.byPointer(
          '/id',
        )!;
        final updated = id.set(p, 'p9');
        expect(updated.id, 'p9');
        expect(updated.price, 9.99);
      });

      test(
        'every registry entry writes through with a correctly typed value',
        () {
          for (final field in ProductFields.all) {
            final current = field.get(p);
            final next = field.set(p, current);
            expect(field.get(next), current, reason: field.pointer);
          }
        },
      );

      test(
        'a mistyped value fails as TypeError inside set, never silently',
        () {
          final price = ProductFields.all.byPointer('/price')!;
          expect(() => price.set(p, 'not-a-double'), throwsA(isA<TypeError>()));
        },
      );

      test('the registry contents cannot be mutated in place', () {
        // `final` alone only prevents reassigning the list; an unmodifiable
        // list also stops a caller from removing an entry and breaking every
        // later `byPointer` lookup (review finding).
        expect(
          () => ProductFields.all.removeWhere((f) => f.name == 'price'),
          throwsUnsupportedError,
        );
        expect(ProductFields.all.byPointer('/price'), isNotNull);
      });

      test('preserves name / jsonKey / pointer', () {
        final erased = ProductFields.price.asObject;
        expect(erased.name, 'price');
        expect(erased.jsonKey, 'price');
        expect(erased.pointer, '/price');
      });

      test('the erased descriptor is a lens-compatible write path', () {
        final lens = ProductFields.all.byPointer('/note')!.lens;
        expect(lens.set(expensive, 'wrapped').note, 'wrapped');
      });
    });

    test('lens bridge reuses the lens layer', () {
      final lens = ProductFields.price.lens;
      expect(lens, isA<ZorphyLens<Product, double>>());
      expect(lens.path, '/price');
      expect(lens.get(p), 9.99);
      expect(lens.set(p, 1.5).price, 1.5);
    });
  });

  group('ZorphyField equality predicates', () {
    test('equals / notEquals', () {
      expect(ProductFields.id.equals('p1').matches(p), isTrue);
      expect(ProductFields.id.equals('p2').matches(p), isFalse);
      expect(ProductFields.id.notEquals('p2').matches(p), isTrue);
    });

    test('isIn', () {
      final f = ProductFields.id.isIn(['p1', 'p3']);
      expect(f.matches(p), isTrue);
      expect(f.matches(expensive), isFalse);
    });

    test('isNull / isNotNull', () {
      expect(ProductFields.note.isNull().matches(p), isTrue);
      expect(ProductFields.note.isNull().matches(expensive), isFalse);
      expect(ProductFields.note.isNotNull().matches(expensive), isTrue);
    });
  });

  group('comparable extension', () {
    test('lessThan / lessThanOrEqual / greaterThan / greaterThanOrEqual', () {
      expect(ProductFields.price.lessThan(100).matches(p), isTrue);
      expect(ProductFields.price.lessThan(100).matches(expensive), isFalse);
      expect(ProductFields.price.lessThanOrEqual(9.99).matches(p), isTrue);
      expect(ProductFields.price.greaterThan(100).matches(expensive), isTrue);
      expect(
        ProductFields.price.greaterThanOrEqual(149.0).matches(expensive),
        isTrue,
      );
    });
  });

  group('string extension', () {
    test('contains is case sensitive by default', () {
      expect(ProductFields.id.contains('p').matches(p), isTrue);
      expect(ProductFields.id.contains('P').matches(p), isFalse);
      expect(
        ProductFields.id.contains('P', caseSensitive: false).matches(p),
        isTrue,
      );
    });

    test('startsWith', () {
      expect(ProductFields.id.startsWith('p1').matches(p), isTrue);
      expect(ProductFields.id.startsWith('p2').matches(p), isFalse);
    });
  });

  group('ZorphySort', () {
    test('asc / desc build the sort', () {
      expect(ProductFields.price.asc().descending, isFalse);
      expect(ProductFields.price.desc().descending, isTrue);
    });

    test('compare orders by the field', () {
      const a = Product('a', 1.0);
      const b = Product('b', 2.0);
      expect(ProductFields.price.asc().compare(a, b), isNegative);
      expect(ProductFields.price.desc().compare(a, b), isPositive);
      expect(ProductFields.id.asc().compare(a, b), isNegative);
    });

    test('nulls sort last in either direction', () {
      const withNull = Product('c', 3.0, null);
      const withNote = Product('d', 0.5, 'x');
      expect(ProductFields.note.asc().compare(withNull, withNote), isPositive);
      expect(ProductFields.note.desc().compare(withNull, withNote), isPositive);
    });
  });

  group('wire round-trips', () {
    test('filter toWire / fromWire preserves matching', () {
      final fields = ProductFields.all;
      final original = ProductFields.price
          .lessThan(100)
          .and(ProductFields.id.startsWith('p'));
      final restored = ZorphyFilter.fromWire<Product>(
        original.toWire(),
        (pointer) => fields.byPointer(pointer),
      );
      expect(restored.matches(p), isTrue);
      expect(restored.matches(expensive), isFalse);
    });

    test('every operator survives a wire round-trip', () {
      final fields = ProductFields.all;
      final filters = <ZorphyFilter<Product>>[
        ProductFields.id.equals('p1'),
        ProductFields.id.notEquals('p1'),
        ProductFields.id.isIn(['p1', 'p9']),
        ProductFields.note.isNull(),
        ProductFields.note.isNotNull(),
        ProductFields.price.lessThan(100),
        ProductFields.price.lessThanOrEqual(9.99),
        ProductFields.price.greaterThan(100),
        ProductFields.price.greaterThanOrEqual(9.99),
        ProductFields.id.contains('1'),
        ProductFields.id.startsWith('p'),
        ProductFields.price.greaterThan(0).or(ProductFields.id.equals('zzz')),
        ProductFields.id.equals('p1').not(),
        ProductFields.price
            .greaterThan(0)
            .and(ProductFields.id.equals('p1').not()),
      ];
      for (final original in filters) {
        final restored = ZorphyFilter.fromWire<Product>(
          original.toWire(),
          (pointer) => fields.byPointer(pointer),
        );
        expect(
          restored.matches(p),
          original.matches(p),
          reason: '${original.toWire()} mismatches on $p after round-trip',
        );
        expect(
          restored.matches(expensive),
          original.matches(expensive),
          reason: '${original.toWire()} mismatches on $expensive',
        );
      }
    });

    test('sort toWire / fromWire preserves ordering', () {
      final fields = ProductFields.all;
      const items = [Product('a', 2.0), Product('b', 1.0), Product('c', 3.0)];
      for (final sort in [
        ProductFields.price.asc(),
        ProductFields.price.desc(),
      ]) {
        final restored = ZorphySort.fromWire<Product>(
          sort.toWire(),
          (pointer) => fields.byPointer(pointer),
        );
        expect(
          restored.sort(items).map((p) => p.id).toList(),
          sort.sort(items).map((p) => p.id).toList(),
        );
        expect(restored.descending, sort.descending);
      }
    });

    test('fromWire throws a FormatException on an unknown pointer or op', () {
      expect(
        () => ZorphyFilter.fromWire<Product>(const {
          'field': '/nope',
          'op': 'eq',
          'value': 1,
        }, (pointer) => ProductFields.all.byPointer(pointer)),
        throwsFormatException,
      );
      expect(
        () => ZorphyFilter.fromWire<Product>(const {
          'field': '/id',
          'op': 'wat',
          'value': 1,
        }, (pointer) => ProductFields.all.byPointer(pointer)),
        throwsFormatException,
      );
    });

    test('fromWire throws on wrong-typed values instead of coercing', () {
      ZorphyFilter<Product> build(Map<String, dynamic> wire) =>
          ZorphyFilter.fromWire<Product>(
            wire,
            (pointer) => ProductFields.all.byPointer(pointer),
          );
      // A non-list `in` value must not silently become an empty (match-none)
      // list.
      expect(
        () => build(const {'field': '/id', 'op': 'in', 'value': 'p1'}),
        throwsFormatException,
      );
      // A non-string `contains` / `startsWith` value used to coerce to '',
      // which matches EVERY string — the silent match-ALL the doc warns of.
      expect(
        () => build(const {'field': '/id', 'op': 'contains', 'value': 42}),
        throwsFormatException,
      );
      expect(
        () => build(const {'field': '/id', 'op': 'startsWith', 'value': 42}),
        throwsFormatException,
      );
      // Valid values still round-trip (no over-tightening).
      expect(
        build(const {'field': '/id', 'op': 'contains', 'value': 'p1'})
            .matches(p),
        isTrue,
      );
    });
  });

  // Issue #845 — the complete family per scalar field kind, over the kind
  // matrix fixture above.
  group('issue #845 — filter/sort family per scalar kind', () {
    Listing listing({
      String sellerId = 's1',
      int sku = 7,
      double price = 15.0,
      bool active = true,
      ListingStatus status = ListingStatus.live,
      int lastRefreshedAtMillis = 1_700_000_000_000,
      String? note,
      int? rank,
    }) => Listing(
      sellerId: sellerId,
      sku: sku,
      price: price,
      active: active,
      status: status,
      lastRefreshedAtMillis: lastRefreshedAtMillis,
      note: note,
      rank: rank,
    );

    group('oneOf — the Set-typed spelling of isIn', () {
      test('matches members and rejects non-members (enum)', () {
        final live = ListingFields.status.oneOf({
          ListingStatus.live,
          ListingStatus.archived,
        });
        expect(live.matches(listing(status: ListingStatus.draft)), isFalse);
        expect(live.matches(listing(status: ListingStatus.live)), isTrue);
        expect(live.matches(listing(status: ListingStatus.archived)), isTrue);
      });

      test('matches on a String kind', () {
        final sellers = ListingFields.sellerId.oneOf({'s1', 's3'});
        expect(sellers.matches(listing(sellerId: 's1')), isTrue);
        expect(sellers.matches(listing(sellerId: 's3')), isTrue);
        expect(sellers.matches(listing(sellerId: 's2')), isFalse);
      });

      test('serializes as the in op and round-trips through the wire', () {
        final original = ListingFields.status.oneOf({ListingStatus.archived});
        expect(original.toWire(), {
          'field': '/status',
          'op': 'in',
          'value': [ListingStatus.archived],
        });
        final restored = ZorphyFilter.fromWire<Listing>(
          original.toWire(),
          (pointer) => ListingFields.all.byPointer(pointer),
        );
        expect(
          restored.matches(listing(status: ListingStatus.archived)),
          isTrue,
        );
        expect(restored.matches(listing(status: ListingStatus.live)), isFalse);
      });
    });

    group('inRange — inclusive on both bounds', () {
      test('includes lo and hi, excludes either neighbour (double)', () {
        final midRange = ListingFields.price.inRange(10.0, 20.0);
        expect(midRange.matches(listing(price: 10.0)), isTrue);
        expect(midRange.matches(listing(price: 15.0)), isTrue);
        expect(midRange.matches(listing(price: 20.0)), isTrue);
        expect(midRange.matches(listing(price: 9.99)), isFalse);
        expect(midRange.matches(listing(price: 20.01)), isFalse);
      });

      test('covers a temporal-millis int field', () {
        const now = 1_700_000_100_000;
        final due = ListingFields.lastRefreshedAtMillis.inRange(0, now);
        expect(due.matches(listing(lastRefreshedAtMillis: 0)), isTrue);
        expect(due.matches(listing(lastRefreshedAtMillis: now)), isTrue);
        expect(due.matches(listing(lastRefreshedAtMillis: now + 1)), isFalse);
      });

      test('round-trips through the wire and keeps its bounds', () {
        final original = ListingFields.price.inRange(10.0, 20.0);
        final restored = ZorphyFilter.fromWire<Listing>(
          original.toWire(),
          (pointer) => ListingFields.all.byPointer(pointer),
        );
        for (final candidate in [9.99, 10.0, 15.0, 20.0, 20.01]) {
          expect(
            restored.matches(listing(price: candidate)),
            original.matches(listing(price: candidate)),
            reason: 'price $candidate mismatched after the wire round-trip',
          );
        }
      });
    });

    group('bool kind — only(true) / only(false)', () {
      test('selects the exact truth value', () {
        expect(
          ListingFields.active.only(true).matches(listing(active: true)),
          isTrue,
        );
        expect(
          ListingFields.active.only(true).matches(listing(active: false)),
          isFalse,
        );
        expect(
          ListingFields.active.only(false).matches(listing(active: false)),
          isTrue,
        );
        expect(
          ListingFields.active.only(false).matches(listing(active: true)),
          isFalse,
        );
      });

      test('round-trips as an eq wire', () {
        final original = ListingFields.active.only(false);
        expect(original.toWire(), {
          'field': '/active',
          'op': 'eq',
          'value': false,
        });
        final restored = ZorphyFilter.fromWire<Listing>(
          original.toWire(),
          (pointer) => ListingFields.all.byPointer(pointer),
        );
        expect(restored.matches(listing(active: false)), isTrue);
        expect(restored.matches(listing(active: true)), isFalse);
      });
    });

    group(
      'nullable scalars — the ordering family reaches String? and int?',
      () {
        test('lessThan / lessOrEqual / greaterThan / greaterOrEqual', () {
          final young = listing(rank: 3);
          final old = listing(rank: 40);
          expect(ListingFields.rank.lessThan(10).matches(young), isTrue);
          expect(ListingFields.rank.lessThan(10).matches(old), isFalse);
          expect(ListingFields.rank.lessOrEqual(3).matches(young), isTrue);
          expect(ListingFields.rank.lessOrEqual(2).matches(young), isFalse);
          expect(ListingFields.rank.greaterThan(10).matches(old), isTrue);
          expect(ListingFields.rank.greaterThan(10).matches(young), isFalse);
          expect(ListingFields.rank.greaterOrEqual(40).matches(old), isTrue);
          expect(ListingFields.rank.greaterOrEqual(41).matches(old), isFalse);
          expect(
            ListingFields.note.lessThan('m').matches(listing(note: 'abc')),
            isTrue,
          );
          expect(
            ListingFields.note.lessThan('m').matches(listing(note: 'xyz')),
            isFalse,
          );
        });

        test('a null value never satisfies an ordering predicate', () {
          final noRank = listing();
          for (final filter in <ZorphyFilter<Listing>>[
            ListingFields.rank.lessThan(10),
            ListingFields.rank.lessThanOrEqual(10),
            ListingFields.rank.greaterThan(-10),
            ListingFields.rank.greaterThanOrEqual(-10),
            ListingFields.rank.lessOrEqual(10),
            ListingFields.rank.greaterOrEqual(-10),
            ListingFields.rank.inRange(-100, 100),
          ]) {
            expect(
              filter.matches(noRank),
              isFalse,
              reason: 'a null rank matched ${filter.toWire()}',
            );
          }
          final noNote = listing();
          expect(
            ListingFields.note.lessThanOrEqual('zzz').matches(noNote),
            isFalse,
          );
          expect(
            ListingFields.note.greaterThanOrEqual('').matches(noNote),
            isFalse,
          );
        });

        test('inRange on a nullable int', () {
          final filter = ListingFields.rank.inRange(10, 20);
          expect(filter.matches(listing(rank: 10)), isTrue);
          expect(filter.matches(listing(rank: 15)), isTrue);
          expect(filter.matches(listing(rank: 20)), isTrue);
          expect(filter.matches(listing(rank: 9)), isFalse);
          expect(filter.matches(listing(rank: 21)), isFalse);
        });

        test('round-trips a nullable-field range through the wire', () {
          final original = ListingFields.rank.inRange(10, 20);
          final restored = ZorphyFilter.fromWire<Listing>(
            original.toWire(),
            (pointer) => ListingFields.all.byPointer(pointer),
          );
          for (final rank in [null, 9, 10, 15, 20, 21]) {
            expect(
              restored.matches(listing(rank: rank)),
              original.matches(listing(rank: rank)),
              reason: 'rank $rank mismatched after the wire round-trip',
            );
          }
        });
      },
    );

    group('non-nullable comparable — the issue-named spellings', () {
      test('lessOrEqual / greaterOrEqual mirror lessThanOrEqual family', () {
        expect(
          ListingFields.price.lessOrEqual(15.0).matches(listing()),
          isTrue,
        );
        expect(
          ListingFields.price.lessOrEqual(14.99).matches(listing()),
          isFalse,
        );
        expect(
          ListingFields.price.greaterOrEqual(15.0).matches(listing()),
          isTrue,
        );
        expect(
          ListingFields.price.greaterOrEqual(15.01).matches(listing()),
          isFalse,
        );
        expect(ListingFields.sku.lessOrEqual(7).matches(listing()), isTrue);
        expect(ListingFields.sku.greaterOrEqual(8).matches(listing()), isFalse);
      });
    });

    group('sort — explicit null placement', () {
      final nullNote = listing(note: null);
      final aNote = listing(note: 'a');
      final zNote = listing(note: 'z');

      test('defaults keep nulls last in both directions', () {
        expect(ListingFields.note.asc().compare(nullNote, aNote), isPositive);
        expect(ListingFields.note.desc().compare(nullNote, aNote), isPositive);
        // Presence still orders by direction — the placement only moves nulls.
        expect(ListingFields.note.asc().compare(aNote, zNote), isNegative);
        expect(ListingFields.note.desc().compare(aNote, zNote), isPositive);
      });

      test('nullsFirst: true puts nulls first in both directions', () {
        expect(
          ListingFields.note.asc(nullsFirst: true).compare(nullNote, aNote),
          isNegative,
        );
        expect(
          ListingFields.note.asc(nullsFirst: true).compare(aNote, nullNote),
          isPositive,
        );
        expect(
          ListingFields.note.desc(nullsFirst: true).compare(nullNote, aNote),
          isNegative,
        );
        expect(
          ListingFields.note.desc(nullsFirst: true).compare(aNote, nullNote),
          isPositive,
        );
      });

      test('two nulls compare equal, under either placement', () {
        for (final sort in [
          ListingFields.note.asc(),
          ListingFields.note.desc(),
          ListingFields.note.asc(nullsFirst: true),
          ListingFields.note.desc(nullsFirst: true),
        ]) {
          expect(sort.compare(nullNote, listing(note: null)), 0);
        }
      });

      test('nullsFirst survives the wire round-trip', () {
        final original = ListingFields.note.asc(nullsFirst: true);
        expect(original.toWire(), {
          'field': '/note',
          'descending': false,
          'nullsFirst': true,
        });
        final restored = ZorphySort.fromWire<Listing>(
          original.toWire(),
          (pointer) => ListingFields.all.byPointer(pointer),
        );
        expect(restored.nullsFirst, isTrue);
        expect(restored.compare(nullNote, aNote), isNegative);
      });

      test('the default wire stays two keys', () {
        expect(ListingFields.note.asc().toWire(), {
          'field': '/note',
          'descending': false,
        });
        expect(ListingFields.note.asc().nullsFirst, isFalse);
        expect(ListingFields.note.desc(nullsFirst: true).descending, isTrue);
        expect(
          ZorphySort.fromWire<Listing>({
            'field': '/note',
            'descending': false,
          }, (pointer) => ListingFields.all.byPointer(pointer)).nullsFirst,
          isFalse,
        );
      });

      test('a non-bool nullsFirst on the wire throws FormatException (issue #1444)', () {
        expect(
          () => ZorphySort.fromWire<Listing>({
            'field': '/note',
            'descending': false,
            'nullsFirst': 'true',
          }, (pointer) => ListingFields.all.byPointer(pointer)),
          throwsFormatException,
        );
      });

      test('enum fields order by declaration index', () {
        final draft = listing(status: ListingStatus.draft);
        final live = listing(status: ListingStatus.live);
        final archived = listing(status: ListingStatus.archived);
        expect(ListingFields.status.asc().compare(draft, live), isNegative);
        expect(ListingFields.status.asc().compare(live, archived), isNegative);
        expect(ListingFields.status.asc().compare(archived, draft), isPositive);
        expect(ListingFields.status.desc().compare(draft, live), isPositive);
        expect(
          ListingFields.status.desc().compare(archived, draft),
          isNegative,
        );
        expect(ListingFields.status.asc().compare(live, live), 0);
        expect(
          ListingFields.status
              .asc()
              .sort([archived, draft, live])
              .map((l) => l.status),
          [ListingStatus.draft, ListingStatus.live, ListingStatus.archived],
        );
      });

      test('bool fields order false before true', () {
        final off = listing(active: false);
        final on = listing(active: true);
        expect(ListingFields.active.asc().compare(off, on), isNegative);
        expect(ListingFields.active.asc().compare(on, off), isPositive);
        expect(ListingFields.active.asc().compare(on, on), 0);
        expect(ListingFields.active.desc().compare(off, on), isPositive);
        expect(ListingFields.active.desc().compare(on, off), isNegative);
        expect(
          ListingFields.active.asc().sort([on, off]).map((l) => l.active),
          [false, true],
        );
      });
    });
  });

  // Issue #1000: one contract row per scalar kind of the `Listing` matrix.
  // The #845 group above proves each family member individually; this group
  // asserts the kind × filter × sort surface in one place, so a kind that
  // loses an operation (or a new kind added without a row) is a single
  // failing contract instead of a silently missing test. Rows are
  // representative, not exhaustive: the plain `int` row covers the shared
  // runtime kind's complete filter/sort surface, while the `int millis`,
  // `int?`, `String?` and enum rows assert the members specific to their
  // kind (nullable matching, null ordering, enum ordering).
  group('issue #1000 — field-kind × filter × sort contract', () {
    Listing item({
      String sellerId = 's1',
      int sku = 7,
      double price = 15.0,
      bool active = true,
      ListingStatus status = ListingStatus.live,
      int lastRefreshedAtMillis = 1000,
      String? note,
      int? rank,
    }) => Listing(
      sellerId: sellerId,
      sku: sku,
      price: price,
      active: active,
      status: status,
      lastRefreshedAtMillis: lastRefreshedAtMillis,
      note: note,
      rank: rank,
    );

    final contract = <String, void Function()>{
      'String': () {
        final base = item();
        expect(ListingFields.sellerId.equals('s1').matches(base), isTrue);
        expect(ListingFields.sellerId.notEquals('s1').matches(base), isFalse);
        expect(ListingFields.sellerId.isIn({'s1'}).matches(base), isTrue);
        expect(ListingFields.sellerId.oneOf({'s1'}).matches(base), isTrue);
        expect(ListingFields.sellerId.isNull().matches(base), isFalse);
        expect(ListingFields.sellerId.isNotNull().matches(base), isTrue);
        expect(ListingFields.sellerId.contains('s').matches(base), isTrue);
        expect(ListingFields.sellerId.startsWith('s').matches(base), isTrue);
        expect(
          ListingFields.sellerId.asc().compare(base, item(sellerId: 's2')),
          isNegative,
        );
        expect(
          ListingFields.sellerId.desc().compare(base, item(sellerId: 's2')),
          isPositive,
        );
      },
      'int': () {
        final base = item(sku: 7);
        expect(ListingFields.sku.equals(7).matches(base), isTrue);
        expect(ListingFields.sku.notEquals(7).matches(base), isFalse);
        expect(ListingFields.sku.isIn({7, 8}).matches(base), isTrue);
        expect(ListingFields.sku.oneOf({7}).matches(base), isTrue);
        expect(ListingFields.sku.isNull().matches(base), isFalse);
        expect(ListingFields.sku.isNotNull().matches(base), isTrue);
        expect(ListingFields.sku.lessThan(8).matches(base), isTrue);
        expect(ListingFields.sku.lessThanOrEqual(7).matches(base), isTrue);
        expect(ListingFields.sku.greaterThan(6).matches(base), isTrue);
        expect(ListingFields.sku.greaterThanOrEqual(7).matches(base), isTrue);
        expect(ListingFields.sku.lessOrEqual(7).matches(base), isTrue);
        expect(ListingFields.sku.greaterOrEqual(7).matches(base), isTrue);
        expect(ListingFields.sku.inRange(6, 8).matches(base), isTrue);
        expect(ListingFields.sku.inRange(8, 9).matches(base), isFalse);
        expect(ListingFields.sku.asc().compare(base, item(sku: 8)), isNegative);
        expect(
          ListingFields.sku.desc().compare(base, item(sku: 8)),
          isPositive,
        );
      },
      'double': () {
        final base = item(price: 15.0);
        expect(ListingFields.price.equals(15.0).matches(base), isTrue);
        expect(ListingFields.price.notEquals(15.0).matches(base), isFalse);
        expect(ListingFields.price.isIn({15.0, 16.0}).matches(base), isTrue);
        expect(ListingFields.price.oneOf({15.0}).matches(base), isTrue);
        expect(ListingFields.price.isNull().matches(base), isFalse);
        expect(ListingFields.price.isNotNull().matches(base), isTrue);
        expect(ListingFields.price.lessThan(16.0).matches(base), isTrue);
        expect(ListingFields.price.lessThanOrEqual(15.0).matches(base), isTrue);
        expect(ListingFields.price.greaterThan(14.0).matches(base), isTrue);
        expect(
          ListingFields.price.greaterThanOrEqual(15.0).matches(base),
          isTrue,
        );
        expect(ListingFields.price.lessOrEqual(15.0).matches(base), isTrue);
        expect(ListingFields.price.greaterOrEqual(15.0).matches(base), isTrue);
        expect(ListingFields.price.inRange(10.0, 20.0).matches(base), isTrue);
        expect(ListingFields.price.inRange(16.0, 20.0).matches(base), isFalse);
        expect(
          ListingFields.price.asc().compare(base, item(price: 16.0)),
          isNegative,
        );
        expect(
          ListingFields.price.desc().compare(base, item(price: 16.0)),
          isPositive,
        );
      },
      'bool': () {
        final on = item(active: true);
        final off = item(active: false);
        expect(ListingFields.active.equals(true).matches(on), isTrue);
        expect(ListingFields.active.notEquals(true).matches(on), isFalse);
        expect(ListingFields.active.isIn({true}).matches(on), isTrue);
        expect(ListingFields.active.only(true).matches(on), isTrue);
        expect(ListingFields.active.only(false).matches(on), isFalse);
        expect(ListingFields.active.only(false).matches(off), isTrue);
        expect(ListingFields.active.isNull().matches(on), isFalse);
        expect(ListingFields.active.isNotNull().matches(on), isTrue);
        expect(ListingFields.active.asc().compare(off, on), isNegative);
        expect(ListingFields.active.desc().compare(off, on), isPositive);
      },
      'enum': () {
        final base = item(status: ListingStatus.live);
        expect(
          ListingFields.status.equals(ListingStatus.live).matches(base),
          isTrue,
        );
        expect(
          ListingFields.status
              .oneOf({ListingStatus.live, ListingStatus.archived})
              .matches(base),
          isTrue,
        );
        expect(
          ListingFields.status.oneOf({ListingStatus.draft}).matches(base),
          isFalse,
        );
        expect(ListingFields.status.isNull().matches(base), isFalse);
        expect(ListingFields.status.isNotNull().matches(base), isTrue);
        // Enums order by declaration index: draft < live < archived.
        expect(
          ListingFields.status.asc().compare(
            item(status: ListingStatus.live),
            item(status: ListingStatus.archived),
          ),
          isNegative,
        );
        expect(
          ListingFields.status.desc().compare(
            item(status: ListingStatus.live),
            item(status: ListingStatus.archived),
          ),
          isPositive,
        );
      },
      'int millis': () {
        final base = item(lastRefreshedAtMillis: 1000);
        expect(
          ListingFields.lastRefreshedAtMillis.inRange(0, 2000).matches(base),
          isTrue,
        );
        expect(
          ListingFields.lastRefreshedAtMillis.lessThan(1001).matches(base),
          isTrue,
        );
        expect(
          ListingFields.lastRefreshedAtMillis.greaterThan(999).matches(base),
          isTrue,
        );
        expect(
          ListingFields.lastRefreshedAtMillis.asc().compare(
            base,
            item(lastRefreshedAtMillis: 2000),
          ),
          isNegative,
        );
      },
      'String?': () {
        final absent = item();
        final present = item(note: 'n1');
        expect(ListingFields.note.isNull().matches(absent), isTrue);
        expect(ListingFields.note.isNull().matches(present), isFalse);
        expect(ListingFields.note.isNotNull().matches(present), isTrue);
        expect(ListingFields.note.equals('n1').matches(present), isTrue);
        expect(ListingFields.note.notEquals('n1').matches(present), isFalse);
        expect(ListingFields.note.isIn({'n1'}).matches(present), isTrue);
        expect(ListingFields.note.oneOf({'n1'}).matches(present), isTrue);
        // Nulls sort last by default, in both directions.
        expect(ListingFields.note.asc().compare(present, absent), isNegative);
        expect(ListingFields.note.desc().compare(present, absent), isNegative);
        expect(
          ListingFields.note.asc(nullsFirst: true).compare(absent, present),
          isNegative,
        );
      },
      'int?': () {
        final absent = item();
        final present = item(rank: 5);
        expect(ListingFields.rank.isNull().matches(absent), isTrue);
        expect(ListingFields.rank.isNotNull().matches(present), isTrue);
        expect(ListingFields.rank.equals(5).matches(present), isTrue);
        expect(ListingFields.rank.lessThan(6).matches(present), isTrue);
        expect(ListingFields.rank.lessThanOrEqual(5).matches(present), isTrue);
        expect(ListingFields.rank.greaterThan(4).matches(present), isTrue);
        expect(
          ListingFields.rank.greaterThanOrEqual(5).matches(present),
          isTrue,
        );
        expect(ListingFields.rank.inRange(4, 6).matches(present), isTrue);
        // An ordering predicate never matches a null value (issue #845 A7).
        expect(ListingFields.rank.lessThan(6).matches(absent), isFalse);
        expect(
          ListingFields.rank.asc().compare(present, item(rank: 6)),
          isNegative,
        );
        expect(
          ListingFields.rank.asc(nullsFirst: true).compare(absent, present),
          isNegative,
        );
      },
    };

    for (final row in contract.entries) {
      test('${row.key} offers its full filter and sort surface', row.value);
    }
  });

  group('ZorphyField annotation wire metadata (#1025)', () {
    test('annotation form defaults name/jsonKey/pointer/wireName/ignore', () {
      const bare = ZorphyField();
      expect(bare.name, '');
      expect(bare.jsonKey, '');
      expect(bare.pointer, '');
      expect(bare.wireName, isNull);
      expect(bare.ignore, isFalse);
      expect(bare.includeInDigest, isTrue);

      const meta = ZorphyField(wireName: 'external_id', ignore: true);
      expect(meta.wireName, 'external_id');
      expect(meta.ignore, isTrue);
    });

    // Issue #1273: a field may stay on the wire (crash-recovery payload) while
    // being excluded from the intent's durable identity digest.
    test('includeInDigest is declarable and defaults to true', () {
      expect(const ZorphyField().includeInDigest, isTrue);
      expect(
        const ZorphyField(includeInDigest: false).includeInDigest,
        isFalse,
      );
    });

    // Issue #1210: a consumer enabling `strict-inference` gets
    // inference_failure_on_instance_creation on `@ZorphyField()` when an
    // unconstrained type parameter falls back to `dynamic`. The explicit
    // `extends Object?` bounds (the same type set as no bound) make that
    // fallback the bound instead, which is what the analyzer accepts.
    test('a bare annotation instantiates both parameters from bounds', () {
      expect(const ZorphyField().runtimeType, ZorphyField<Object?, Object?>);
    });

    test('asObject preserves wireName and ignore alongside accessors', () {
      const renamed = ZorphyField<Product, String>(
        name: 'id',
        jsonKey: 'product_id',
        pointer: '/product_id',
        wireName: 'product_id',
        ignore: true,
        includeInDigest: false,
        get: ProductFields._getId,
        set: ProductFields._setId,
      );
      final erased = renamed.asObject;
      expect(erased.wireName, 'product_id');
      expect(erased.ignore, isTrue);
      expect(erased.includeInDigest, isFalse);
      expect(erased.jsonKey, 'product_id');
      expect(erased.pointer, '/product_id');
    });
  });

  group('@ZorphyField wire metadata options (issue #1275)', () {
    test(
      'includeIfNull and unknownEnumValue are constant annotation values',
      () {
        const meta = ZorphyField(
          includeIfNull: false,
          unknownEnumValue: _Tier.unknown,
        );
        expect(meta.includeIfNull, isFalse);
        expect(meta.unknownEnumValue, _Tier.unknown);
      },
    );

    test('asObject preserves includeIfNull and unknownEnumValue', () {
      const descriptor = ZorphyField<Product, _Tier>(
        name: 'tier',
        jsonKey: 'tier',
        pointer: '/tier',
        includeIfNull: false,
        unknownEnumValue: _Tier.unknown,
        get: _getTier,
        set: _setTier,
      );
      final erased = descriptor.asObject;
      expect(erased.includeIfNull, isFalse);
      expect(erased.unknownEnumValue, _Tier.unknown);
    });
  });

  group('@ZorphyIndex.path (issue #1275)', () {
    test('declares nested paths alongside name and unique', () {
      const index = ZorphyIndex.path(
        ['current.observedAtMillis'],
        name: 'byObservedAt',
        unique: true,
      );
      expect(index.nestedPaths, ['current.observedAtMillis']);
      expect(index.declared, ['current.observedAtMillis']);
      expect(index.name, 'byObservedAt');
      expect(index.unique, isTrue);
      expect(index.fields, isEmpty);
    });

    test('the symbol form has no declared paths', () {
      const index = ZorphyIndex([#sellerId, #sku]);
      expect(index.nestedPaths, isNull);
      expect(index.componentSymbols, [#sellerId, #sku]);
    });

    test('the path form has no component symbols', () {
      const index = ZorphyIndex.path(['current.observedAtMillis']);
      expect(index.nestedPaths, ['current.observedAtMillis']);
      expect(index.componentSymbols, isEmpty);
    });

    test('reading an annotation-form ZorphyField.get/set throws a descriptive StateError (issue #1462)', () {
      const annotationForm = ZorphyField<Object?, Object?>(
        name: 'x',
        jsonKey: 'x',
        pointer: '/x',
      );
      expect(() => annotationForm.get, throwsA(isA<StateError>()));
      expect(() => annotationForm.set, throwsA(isA<StateError>()));
      expect(
        () => annotationForm.get,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('no runtime getter'),
          ),
        ),
      );
      expect(
        () => annotationForm.set,
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('no runtime setter'),
          ),
        ),
      );
    });
  });
}

_Tier _getTier(Product _) => _Tier.free;
Product _setTier(Product instance, _Tier _) => instance;

enum _Tier { free, unknown }
