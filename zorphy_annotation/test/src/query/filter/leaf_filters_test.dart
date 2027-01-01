import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// TDD5 (issue #1600) — direct mirrored unit tests for the unmirrored
// `zorphy_annotation` runtime primitives in
// `lib/src/query/filter/leaf_filters.dart` (and the Eq..Lte siblings in the
// filter facade they compose with). They were only exercised indirectly
// through codegen tests; these pin the edge contracts directly.

/// A fixture entity with the scalar / nullable / collection shapes the leaf
/// filters discriminate over.
final class Item {
  final String name;
  final int? qty; // nullable int: exercises the null branch
  final int count; // non-null int: numeric boundaries
  final double ratio; // double boundary
  final List<String> tags; // collection: contains / in
  final String? nickname; // nullable string

  const Item({
    this.name = 'alpha',
    this.qty,
    this.count = 10,
    this.ratio = 1.0,
    this.tags = const [],
    this.nickname,
  });
}

// The v2 `ZorphyDescriptorField` descriptors the legacy leaf filters read through
// `getValue` (the same shape `query/field.dart` defines and the generated
// descriptors mirror).
final ZorphyDescriptorField<Item, String> name =
    ZorphyDescriptorField<Item, String>('name', (i) => i.name);
final ZorphyDescriptorField<Item, int?> qty = ZorphyDescriptorField<Item, int?>(
  'qty',
  (i) => i.qty,
);
final ZorphyDescriptorField<Item, int> count = ZorphyDescriptorField<Item, int>(
  'count',
  (i) => i.count,
);
final ZorphyDescriptorField<Item, double> ratio =
    ZorphyDescriptorField<Item, double>('ratio', (i) => i.ratio);
final ZorphyDescriptorField<Item, List<String>> tags =
    ZorphyDescriptorField<Item, List<String>>('tags', (i) => i.tags);
final ZorphyDescriptorField<Item, String?> nickname =
    ZorphyDescriptorField<Item, String?>('nickname', (i) => i.nickname);

void main() {
  group('leaf filter edge values', () {
    // Eq/Neq/Gt/Gte/Lt/Lte/In/Contains over null, empty list, and numeric
    // boundaries. The boundary operators are inclusive/exclusive exactly at
    // the value; null never satisfies a comparison (an absent value is not a
    // number); an empty `in`/collection matches nothing.
    test('Eq/Neq/Gt/Gte/Lt/Lte/In/Contains handle null, empty list, and boundary numeric values', () {
      // --- null: Eq/Neq distinguish null from a value; comparisons reject null ---
      expect(Eq<Item, int?>(qty, null).matches(const Item(qty: null)), isTrue);
      expect(Eq<Item, int?>(qty, null).matches(const Item(qty: 5)), isFalse);
      expect(Neq<Item, int?>(qty, null).matches(const Item(qty: 5)), isTrue);
      expect(
        Neq<Item, int?>(qty, null).matches(const Item(qty: null)),
        isFalse,
      );
      // A comparison against a null field is incomparable -> false, never a throw.
      expect(Gt<Item, int?>(qty, 0).matches(const Item(qty: null)), isFalse);
      expect(Lt<Item, int?>(qty, 0).matches(const Item(qty: null)), isFalse);
      // ...and a null operand on the right is incomparable too.
      expect(Gt<Item, int?>(qty, null).matches(const Item(qty: 5)), isFalse);
      // Contains on a null string is false (not a throw).
      expect(
        Contains<Item, String?>(
          nickname,
          'x',
        ).matches(const Item(nickname: null)),
        isFalse,
      );

      // --- numeric boundaries: inclusive edges inclusive, exclusive edges exclusive ---
      const at10 = Item(count: 10);
      expect(Gt<Item, int>(count, 10).matches(at10), isFalse); // strict
      expect(Gte<Item, int>(count, 10).matches(at10), isTrue); // inclusive
      expect(Lt<Item, int>(count, 10).matches(at10), isFalse);
      expect(Lte<Item, int>(count, 10).matches(at10), isTrue);
      expect(Gt<Item, int>(count, 9).matches(at10), isTrue); // just above
      expect(Lt<Item, int>(count, 11).matches(at10), isTrue); // just below
      // double boundary follows the same edges.
      expect(
        Gte<Item, double>(ratio, 1.0).matches(const Item(ratio: 1.0)),
        isTrue,
      );
      expect(
        Gt<Item, double>(ratio, 1.0).matches(const Item(ratio: 1.0)),
        isFalse,
      );

      // --- empty list: `in` and collection-contains match nothing ---
      expect(InList<Item, int>(count, const []).matches(at10), isFalse);
      expect(
        Has<Item, String>(tags, 'x').matches(const Item(tags: [])),
        isFalse,
      );
      // a non-empty collection behaves normally
      expect(InList<Item, int>(count, const [10, 20]).matches(at10), isTrue);
      expect(InList<Item, int>(count, const [11, 20]).matches(at10), isFalse);
      expect(
        Has<Item, String>(tags, 'x').matches(const Item(tags: ['x', 'y'])),
        isTrue,
      );
      // has on a list uses structural element equality, not identity
      expect(
        Has<Item, String>(tags, 'x').matches(const Item(tags: ['x'])),
        isTrue,
      );
      // Contains is the string-substring filter: true on a substring, false on
      // a non-substring and on null (never a throw).
      expect(
        Contains<Item, String>(name, 'alph').matches(const Item(name: 'alpha')),
        isTrue,
      );
      expect(
        Contains<Item, String>(name, 'zzz').matches(const Item(name: 'alpha')),
        isFalse,
      );
    });
  });

  group('leaf filter serialization', () {
    // The legacy filters serialize to a JSON-compatible map keyed by the field
    // name (or an op object for the relational forms). There is no typed
    // decoder on this surface, so "round-trips without loss" is asserted
    // through the JSON wire: encode -> decode deep-equals the original map for
    // every operator, including null / empty-list / numeric / boolean values.
    test('filter serialization round-trips without loss', () {
      final filters = <Filter<Item>>[
        Eq<Item, String>(name, 'alpha'),
        Neq<Item, String>(name, 'alpha'),
        Gt<Item, int>(count, 10),
        Gte<Item, int>(count, 10),
        Lt<Item, int>(count, 10),
        Lte<Item, int>(count, 10),
        InList<Item, int>(count, const [10, 20]),
        Has<Item, String>(tags, 'x'),
        Contains<Item, String>(name, 'alph'),
        And<Item>([Eq<Item, String>(name, 'alpha'), Gt<Item, int>(count, 5)]),
        Or<Item>([Neq<Item, String>(name, 'a'), Lt<Item, int>(count, 0)]),
        Not<Item>(Eq<Item, String>(name, 'alpha')),
        // a nested filter wraps its inner predicate under the field name
        Nested<Item, String>(name, Eq<Item, String>(name, 'alpha')),
      ];

      for (final filter in filters) {
        final json = filter.toJson();
        // lossless JSON round-trip: encode -> decode deep-equals the original
        expect(jsonDecode(jsonEncode(json)), json, reason: 'round-trip $json');
      }

      // The exact wire shapes, so a lossy or reshaped map fails loudly.
      expect(Eq<Item, String>(name, 'alpha').toJson(), {'name': 'alpha'});
      expect(Neq<Item, String>(name, 'alpha').toJson(), {
        'name': {'neq': 'alpha'},
      });
      expect(Gt<Item, int>(count, 10).toJson(), {
        'count': {'gt': 10},
      });
      expect(Gte<Item, int>(count, 10).toJson(), {
        'count': {'gte': 10},
      });
      expect(Lt<Item, int>(count, 10).toJson(), {
        'count': {'lt': 10},
      });
      expect(Lte<Item, int>(count, 10).toJson(), {
        'count': {'lte': 10},
      });
      expect(InList<Item, int>(count, const [10, 20]).toJson(), {
        'count': {
          'in': [10, 20],
        },
      });
      expect(Has<Item, String>(tags, 'x').toJson(), {
        'tags': {'has': 'x'},
      });
      expect(Contains<Item, String>(name, 'alph').toJson(), {
        'name': {'contains': 'alph'},
      });
      expect(And<Item>([Eq<Item, String>(name, 'alpha')]).toJson(), {
        'and': [
          {'name': 'alpha'},
        ],
      });
      expect(Not<Item>(Eq<Item, String>(name, 'alpha')).toJson(), {
        'not': {'name': 'alpha'},
      });
      expect(
        Nested<Item, String>(name, Eq<Item, String>(name, 'alpha')).toJson(),
        {
          'name': {'name': 'alpha'},
        },
      );
      // a null value survives the JSON round-trip as null, not dropped
      expect(Eq<Item, int?>(qty, null).toJson(), {'qty': null});
      expect(jsonDecode(jsonEncode(Eq<Item, int?>(qty, null).toJson())), {
        'qty': null,
      });
      // an empty list in `in` survives as an empty list
      expect(InList<Item, int>(count, const []).toJson(), {
        'count': {'in': <int>[]},
      });
      expect(
        jsonDecode(jsonEncode(InList<Item, int>(count, const []).toJson())),
        {
          'count': {'in': <int>[]},
        },
      );
    });
  });
}
