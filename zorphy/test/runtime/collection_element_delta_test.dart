// Element-level collection deltas (arrrrny/zorphy#846, ZRP-W4).
//
// A keyed collection is diffed by its ELEMENTS, not as a whole value: a
// refresh where one offer's price moved is one `upsert` op on the wire, and a
// removal in the middle of a long list is one `remove` op instead of a
// whole-list replacement that re-sends every surviving element.
//
// Laws under test:
//   * minimal element diff — one touched element is one op, and its principal
//     key, not its index, is the pointer the delta reports
//   * apply — folding the ops reproduces `next` exactly
//   * compose — two deltas touching different elements compose with no
//     conflict; the same element conflicts
//   * wire — an element delta survives `jsonEncode`/`jsonDecode` through
//     `ZorphyPatchWire.listDelta` unchanged
//   * applyIfPresent — the empty patch is a zero-copy no-op

import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// One seller offer: an entity-like value addressed by its principal key [id].
///
/// A price edit keeps the key, which is exactly what makes an element-level
/// delta expressible: the op names `offer-10`, not "position 10".
final class Offer {
  const Offer(this.id, this.price);

  /// The principal key.
  final String id;

  final double price;

  Offer withPrice(double next) => Offer(id, next);

  /// The transport form a wire codec reads back with [_decodeOffer].
  Map<String, Object?> toJson() => {'id': id, 'price': price};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Offer && other.id == id && other.price == price;

  @override
  int get hashCode => Object.hash(id, price);

  @override
  String toString() => 'Offer($id, $price)';
}

/// 200 offers — the seller-with-many-variants shape the issue measures.
List<Offer> _catalogue() => <Offer>[
  for (var i = 0; i < 200; i++) Offer('offer-$i', i.toDouble()),
];

/// [base] with the price of the element keyed [id] replaced by [price].
List<Offer> _withPrice(List<Offer> base, String id, double price) => <Offer>[
  for (final offer in base) offer.id == id ? offer.withPrice(price) : offer,
];

Object? Function(Offer) get _keyOf =>
    (offer) => offer.id;

Offer? _decodeOffer(
  Object? value,
  String path,
  List<FieldViolation> violations,
) {
  final map = ZorphyPatchWire.asObject(value, path, violations);
  if (map == null) return null;
  final id = ZorphyPatchWire.as<String>(map['id'], '$path/id', violations);
  final price = ZorphyPatchWire.asDouble(
    map['price'],
    '$path/price',
    violations,
  );
  if (id == null || price == null) return null;
  return Offer(id, price);
}

void main() {
  group('ListPatchDelta.diffKeyed', () {
    test('one changed element of 200 encodes exactly one operation', () {
      final previous = _catalogue();
      final next = _withPrice(previous, 'offer-10', 999);

      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        next,
        keyOf: _keyOf,
      );

      expect(delta.ops, hasLength(1), reason: 'one element changed');
      final op = delta.ops.single;
      expect(op, isA<ListUpsert<Offer>>());
      expect((op as ListUpsert<Offer>).key, 'offer-10');
      expect(op.index, 10);
      expect(op.value, Offer('offer-10', 999));
      expect(delta.apply(previous), next);
      expect(delta.changedPaths, {'/offer-10'});
    });

    test(
      'a removal in the middle of 200 is one operation, not a replacement',
      () {
        final previous = _catalogue();
        final next = <Offer>[
          for (final offer in previous)
            if (offer.id != 'offer-7') offer,
        ];

        final delta = ListPatchDelta.diffKeyed<Offer>(
          previous,
          next,
          keyOf: _keyOf,
        );

        expect(delta.ops, hasLength(1), reason: 'one element removed');
        final op = delta.ops.single;
        expect(op, isA<ListRemove<Offer>>());
        expect((op as ListRemove<Offer>).key, 'offer-7');
        expect(op.index, 7);
        expect(delta.apply(previous), next);
        // A removal shifts every later position, so the list itself is the
        // pointer: it subsumes any element edit a merge would try to stack
        // on top of stale indices.
        expect(delta.changedPaths, {''});
      },
    );

    test('an insertion addresses the inserted and the shifted elements', () {
      final previous = _catalogue();
      final next = <Offer>[
        previous[0],
        const Offer('offer-new', 5),
        ...previous.skip(1),
      ];

      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        next,
        keyOf: _keyOf,
      );

      expect(delta.apply(previous), next);
      expect(delta.changedPaths, contains('/offer-new'));
      expect(delta.changedPaths, contains('/offer-1'));
    });

    test(
      'a gone and a changed element diff as one removal plus one upsert',
      () {
        final previous = _catalogue();
        final next = <Offer>[
          for (final offer in _withPrice(previous, 'offer-5', 42))
            if (offer.id != 'offer-9') offer,
        ];

        final delta = ListPatchDelta.diffKeyed<Offer>(
          previous,
          next,
          keyOf: _keyOf,
        );

        expect(delta.apply(previous), next);
        // The removal dominates: its shifted positions make the element
        // pointers unusable for a merge.
        expect(delta.changedPaths, {''});
        expect(delta.ops, hasLength(2));
      },
    );

    test('a reorder upserts the moved elements and nothing else', () {
      final previous = <Offer>[
        const Offer('a', 1),
        const Offer('b', 2),
        const Offer('c', 3),
      ];
      final next = <Offer>[previous[2], previous[0], previous[1]];

      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        next,
        keyOf: _keyOf,
      );

      expect(delta.apply(previous), next);
      expect(delta.changedPaths, {'/a', '/b', '/c'});
      expect(delta.ops.every((op) => op is ListUpsert<Offer>), isTrue);
    });

    test('the same list instance is the canonical empty delta', () {
      final previous = _catalogue();
      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        previous,
        keyOf: _keyOf,
      );

      expect(delta.isEmpty, isTrue);
      expect(identical(delta.apply(previous), previous), isTrue);
    });

    test('content-equal lists carry no op', () {
      final previous = _catalogue();
      final copy = <Offer>[...previous];

      expect(
        ListPatchDelta.diffKeyed<Offer>(previous, copy, keyOf: _keyOf).isEmpty,
        isTrue,
      );
      expect(
        ListPatchDelta.diffKeyed<Offer>(
          previous,
          copy,
          keyOf: _keyOf,
        ).changedPaths,
        isEmpty,
      );
    });
  });

  group('element delta wire', () {
    test('round-trips through jsonEncode and listDelta', () {
      final previous = _catalogue();
      final next = _withPrice(previous, 'offer-10', 999);
      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        next,
        keyOf: _keyOf,
      );

      final encoded = jsonEncode(
        delta.toWire(),
        toEncodable: (value) => (value as Offer).toJson(),
      );
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<Offer>(
        jsonDecode(encoded),
        '/offers',
        violations,
        _decodeOffer,
      );

      expect(violations, isEmpty);
      expect(decoded, delta);
      expect(decoded!.apply(previous), next);
      expect(decoded.changedPaths, {'/offer-10'});
    });

    test('a removal op carries its key and index on the wire', () {
      final previous = _catalogue();
      final next = <Offer>[
        for (final offer in previous)
          if (offer.id != 'offer-7') offer,
      ];
      final wire = ListPatchDelta.diffKeyed<Offer>(
        previous,
        next,
        keyOf: _keyOf,
      ).toWire();

      expect(wire['ops'], [
        {'op': 'remove', 'index': 7, 'key': 'offer-7'},
      ]);
    });

    test('an unknown op kind is a violation, never a silent drop', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<int>(
        const {
          'ops': [
            {'op': 'merge', 'index': 0},
          ],
        },
        '/items',
        violations,
        (value, path, violations) =>
            ZorphyPatchWire.as<int>(value, path, violations),
      );

      expect(decoded, isNull);
      expect(violations, hasLength(1));
      expect(
        violations.single.expected,
        allOf(contains('upsert'), contains('remove')),
      );
    });
  });

  group('element ops outside a keyed diff', () {
    test('an unkeyed upsert addresses its index', () {
      final upsert = ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
        ListPatchOp<Offer>.upsert(2, const Offer('offer-2', 2)),
      ]);

      expect(upsert.changedPaths, {'/2'});
    });

    test('a removal addresses the list, never a stale index', () {
      final removal = ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
        ListPatchOp<Offer>.remove(1, key: 'offer-1'),
      ]);

      expect(removal.changedPaths, {''});
    });

    test('a positional edit is a pointer, a tail append is the list', () {
      expect(
        ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
          ListPatchOp<Offer>.updateAt(0, const Offer('offer-0', 0)),
        ]).changedPaths,
        {'/0'},
      );
      expect(
        ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
          ListPatchOp<Offer>.removeAt(1),
        ]).changedPaths,
        {''},
      );
      // The tail position of an append is only known against a base, so the
      // whole list is the pointer.
      expect(
        ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
          ListPatchOp<Offer>.append(const Offer('offer-9', 9)),
        ]).changedPaths,
        {''},
      );
    });

    test('ops compare by value', () {
      const first = ListPatchOp<Offer>.upsert(1, Offer('a', 1), key: 'a');
      const second = ListPatchOp<Offer>.upsert(1, Offer('a', 1), key: 'a');
      const other = ListPatchOp<Offer>.upsert(1, Offer('a', 2), key: 'a');
      const removal = ListPatchOp<Offer>.remove(1, key: 'a');
      const removalCopy = ListPatchOp<Offer>.remove(1, key: 'a');

      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(first, isNot(other));
      expect(removal, removalCopy);
      expect(removal.hashCode, removalCopy.hashCode);
      expect(removal, isNot(first));
      expect(first.toString(), contains('upsert(1, a'));
      expect(removal.toString(), contains('remove(1, a'));
      expect(
        ListUpsert<Offer>(1, const Offer('a', 1)),
        isNot(ListUpsert<Offer>(2, const Offer('a', 1))),
      );
      expect(ListRemove<Offer>(1), isNot(ListRemove<Offer>(2)));
    });
  });

  group('decoding element ops', () {
    test('an upsert keeps the length a later index is checked against', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<Offer>(
        const {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [
                {'id': 'a', 'price': 1},
                {'id': 'b', 'price': 2},
              ],
            },
            {
              'op': 'upsert',
              'index': 5,
              'key': 'f',
              'value': {'id': 'f', 'price': 6},
            },
            {
              'op': 'updateAt',
              'index': 5,
              'item': {'id': 'f', 'price': 7},
            },
          ],
        },
        '/offers',
        violations,
        _decodeOffer,
      );

      // The upsert index 5 is beyond the known length 2, so it is itself a
      // decode violation and the later updateAt index 5 is still out of
      // range: the all-or-nothing decoder refuses the delta instead of
      // letting apply throw a RangeError.
      expect(decoded, isNull);
      expect(violations.map((v) => v.path).toList(), [
        '/offers/ops/1/index',
        '/offers/ops/2/index',
      ]);
    });

    test('an in-range upsert keeps the length', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<Offer>(
        const {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [
                {'id': 'a', 'price': 1},
                {'id': 'b', 'price': 2},
                {'id': 'c', 'price': 3},
              ],
            },
            {
              'op': 'upsert',
              'index': 1,
              'key': 'b',
              'value': {'id': 'b', 'price': 20},
            },
            {
              'op': 'updateAt',
              'index': 2,
              'item': {'id': 'c', 'price': 30},
            },
          ],
        },
        '/offers',
        violations,
        _decodeOffer,
      );

      expect(violations, isEmpty);
      expect(
        decoded!.apply(const <Offer>[
          Offer('a', 1),
          Offer('b', 2),
          Offer('c', 3),
        ]),
        const <Offer>[Offer('a', 1), Offer('b', 20), Offer('c', 30)],
      );
    });

    test('a removal shrinks the length a later index is checked against', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<Offer>(
        const {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [
                {'id': 'a', 'price': 1},
                {'id': 'b', 'price': 2},
                {'id': 'c', 'price': 3},
              ],
            },
            {'op': 'remove', 'index': 2, 'key': 'c'},
            {
              'op': 'updateAt',
              'index': 2,
              'item': {'id': 'x', 'price': 9},
            },
          ],
        },
        '/offers',
        violations,
        _decodeOffer,
      );

      expect(decoded, isNull);
      expect(violations.single.path, '/offers/ops/2/index');
    });

    test('an upsert without a value is a violation', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<int>(
        const {
          'ops': [
            {'op': 'upsert', 'index': 0},
          ],
        },
        '/items',
        violations,
        (value, path, violations) =>
            ZorphyPatchWire.as<int>(value, path, violations),
      );

      expect(decoded, isNull);
      expect(violations.single.path, '/items/ops/0/value');
    });

    test('an element that fails to decode fails the whole delta', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.listDelta<Offer>(
        const {
          'ops': [
            {
              'op': 'upsert',
              'index': 0,
              'value': {'id': 'a'},
            },
          ],
        },
        '/offers',
        violations,
        _decodeOffer,
      );

      expect(decoded, isNull);
      expect(violations.single.path, '/offers/ops/0/value/price');
    });
  });

  group('map delta pointers', () {
    test('a keyed edit addresses the entry, a replacement the whole map', () {
      final edited = MapPatchDelta.diff<String, int>(
        const {'a': 1, 'b': 2},
        const {'a': 1, 'b': 3, 'c': 4},
      );
      expect(edited.changedPaths, {'/b', '/c'});

      final dropped = MapPatchDelta.diff<String, int>(
        const {'a': 1, 'b': 2},
        const {'a': 1},
      );
      expect(dropped.changedPaths, {'/b'});

      final replaced = MapPatchDelta<String, int>(
        const <MapPatchOp<String, int>>[
          MapPatchOp<String, int>.replaceAll({'a': 1}),
        ],
      );
      expect(replaced.changedPaths, {''});
    });

    test('keys are escaped as one JSON Pointer token', () {
      expect(
        MapPatchDelta<String, int>(const <MapPatchOp<String, int>>[
          MapPatchOp<String, int>.put('a/b', 1),
        ]).changedPaths,
        {'/a~1b'},
      );
      expect(
        MapPatchDelta<String, int>(const <MapPatchOp<String, int>>[
          MapPatchOp<String, int>.remove('a~1b'),
        ]).changedPaths,
        {'/a~01b'},
      );
      expect(
        ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
          ListPatchOp<Offer>.upsert(0, const Offer('a/b', 1), key: 'a/b'),
        ]).changedPaths,
        {'/a~1b'},
      );
    });

    test('an escaped key does not conflict with its unescaped prefix', () {
      final parent = _OffersPatch({
        _OffersField.scores: MapPatchDelta<String, int>(
          const <MapPatchOp<String, int>>[MapPatchOp<String, int>.put('a', 1)],
        ),
      });
      final child = _OffersPatch({
        _OffersField.scores: MapPatchDelta<String, int>(
          const <MapPatchOp<String, int>>[
            MapPatchOp<String, int>.put('a/b', 1),
          ],
        ),
      });

      expect(parent.changedPaths, {'/scores/a'});
      expect(child.changedPaths, {'/scores/a~1b'});
      expect(parent.conflictingPaths(child), isEmpty);
      expect(child.conflictingPaths(parent), isEmpty);
    });
  });

  group('PatchBase element pointers', () {
    test('a carried delta addresses each touched element', () {
      final previous = _catalogue();
      final delta = ListPatchDelta.diffKeyed<Offer>(
        previous,
        _withPrice(previous, 'offer-10', 999),
        keyOf: _keyOf,
      );

      final patch = _OffersPatch({_OffersField.offers: delta});

      expect(patch.changedPaths, {'/offers/offer-10'});
    });

    test('a whole-list replacement addresses the field itself', () {
      final patch = _OffersPatch({
        _OffersField.offers: ListPatchDelta<Offer>(const <ListPatchOp<Offer>>[
          ListPatchOp<Offer>.replaceAll([Offer('offer-1', 1)]),
        ]),
      });

      expect(patch.changedPaths, {'/offers'});
    });

    test('a carried map delta addresses each touched entry', () {
      final patch = _OffersPatch({
        _OffersField.scores: MapPatchDelta.diff<String, int>(
          const {'a': 1},
          const {'a': 2},
        ),
      });

      expect(patch.changedPaths, {'/scores/a'});
    });
  });

  group('three-way merge of element deltas', () {
    test('different elements compose with no conflict', () {
      final catalogue = _catalogue();
      const base = _Offers(offers: <Offer>[], title: 'catalogue');
      final target = _Offers(offers: catalogue, title: 'catalogue');
      final left = ListPatchDelta.diffKeyed<Offer>(
        catalogue,
        _withPrice(catalogue, 'offer-3', 300),
        keyOf: _keyOf,
      );
      final right = ListPatchDelta.diffKeyed<Offer>(
        catalogue,
        _withPrice(catalogue, 'offer-150', 1500),
        keyOf: _keyOf,
      );

      final mine = _OffersPatch({_OffersField.offers: left});
      final theirs = _OffersPatch({_OffersField.offers: right});

      expect(mine.conflictingPaths(theirs), isEmpty);
      final merged = mine.compose(theirs);
      expect(merged.changedPaths, {'/offers/offer-3', '/offers/offer-150'});
      expect(
        merged.apply(target),
        _Offers(
          offers: _withPrice(
            _withPrice(catalogue, 'offer-3', 300),
            'offer-150',
            1500,
          ),
          title: 'catalogue',
        ),
      );
      expect(
        merged.apply(target).offers,
        _withPrice(_withPrice(catalogue, 'offer-3', 300), 'offer-150', 1500),
      );
      // `base` is the empty-carried patch's target; it must stay untouched.
      expect(base.offers, isEmpty);
    });

    test('the same element conflicts', () {
      final base = _catalogue();
      final mine = _OffersPatch({
        _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(
          base,
          _withPrice(base, 'offer-3', 300),
          keyOf: _keyOf,
        ),
      });
      final theirs = _OffersPatch({
        _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(
          base,
          _withPrice(base, 'offer-3', 301),
          keyOf: _keyOf,
        ),
      });

      expect(mine.conflictingPaths(theirs), {'/offers/offer-3'});
    });

    test('a removal conflicts with an edit elsewhere in the list', () {
      final catalogue = _catalogue();
      final removal = _OffersPatch({
        _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(catalogue, <Offer>[
          for (final offer in catalogue)
            if (offer.id != 'offer-1') offer,
        ], keyOf: _keyOf),
      });
      final edit = _OffersPatch({
        _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(
          catalogue,
          _withPrice(catalogue, 'offer-199', 999),
          keyOf: _keyOf,
        ),
      });

      expect(edit.changedPaths, {'/offers/offer-199'});
      // Element deltas are positional on the wire and compose concatenates,
      // so the edit's index is stale after the removal: merging blindly has
      // no RangeError to announce it (index 199 >= the 199-length result
      // appends instead of editing). The removal reports the collection
      // pointer so the merge gate refuses the pair instead.
      expect(removal.changedPaths, {'/offers'});
      expect(removal.conflictingPaths(edit), {'/offers'});
      expect(edit.conflictingPaths(removal), {'/offers'});
    });

    test('a whole-list replacement conflicts with an element edit', () {
      final base = _catalogue();
      final elementEdit = _OffersPatch({
        _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(
          base,
          _withPrice(base, 'offer-3', 300),
          keyOf: _keyOf,
        ),
      });
      final replacement = _OffersPatch({
        _OffersField.offers: ListPatchDelta<Offer>(<ListPatchOp<Offer>>[
          ListPatchOp<Offer>.replaceAll(base),
        ]),
      });

      expect(elementEdit.conflictingPaths(replacement), {'/offers'});
      expect(replacement.conflictingPaths(elementEdit), {'/offers'});
    });
  });

  group('applyIfPresent', () {
    test('an empty patch returns the target itself', () {
      const target = _Offers(offers: <Offer>[], title: 'catalogue');

      expect(
        identical(const _OffersPatch.empty().applyIfPresent(target), target),
        isTrue,
        reason: 'an empty patch is a zero-copy no-op',
      );
    });

    test('a non-empty patch applies', () {
      const target = _Offers(offers: <Offer>[], title: 'catalogue');
      final patch = _OffersPatch({_OffersField.title: 'renamed'});

      expect(patch.applyIfPresent(target).title, 'renamed');
      expect(identical(patch.applyIfPresent(target), target), isFalse);
    });
  });
}

enum _OffersField { offers, scores, title }

final class _Offers {
  const _Offers({
    required this.offers,
    required this.title,
    this.scores = const <String, int>{},
  });

  final List<Offer> offers;
  final Map<String, int> scores;
  final String title;

  _Offers copyWith({
    List<Offer>? offers,
    Map<String, int>? scores,
    String? title,
  }) => _Offers(
    offers: offers ?? this.offers,
    scores: scores ?? this.scores,
    title: title ?? this.title,
  );

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _Offers) return false;
    if (other.title != title) return false;
    if (other.offers.length != offers.length) return false;
    for (var i = 0; i < offers.length; i++) {
      if (other.offers[i] != offers[i]) return false;
    }
    if (other.scores.length != scores.length) return false;
    for (final entry in scores.entries) {
      if (other.scores[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(title, Object.hashAll(offers), scores.length);

  @override
  String toString() => '_Offers($title, ${offers.length} offers)';
}

/// The consumer shape the issue names: a patch over a collection field whose
/// carried change IS a delta, folded by `apply` and composed by `compose`.
final class _OffersPatch extends PatchBase<_Offers, _OffersField> {
  _OffersPatch([Map<_OffersField, dynamic>? super.patchMap]);

  const _OffersPatch.empty() : super.empty();

  @override
  bool get isEmpty => patchMap.isEmpty;

  @override
  _Offers apply(_Offers target) {
    if (isEmpty) return target;
    var offers = target.offers;
    var scores = target.scores;
    final carried = patchMap[_OffersField.offers];
    if (carried is ListPatchDelta<Offer>) {
      offers = carried.apply(offers);
    } else if (carried is List<Offer>) {
      offers = carried;
    }
    final carriedScores = patchMap[_OffersField.scores];
    if (carriedScores is MapPatchDelta<String, int>) {
      scores = carriedScores.apply(scores);
    } else if (carriedScores is Map<String, int>) {
      scores = carriedScores;
    }
    final title = patchMap[_OffersField.title] as String? ?? target.title;
    return _Offers(offers: offers, scores: scores, title: title);
  }

  _Offers applyTo(_Offers entity) => apply(entity);

  @override
  _OffersPatch compose(covariant _OffersPatch next) {
    if (next.isEmpty) return this;
    if (isEmpty) return next;
    final merged = <_OffersField, dynamic>{...patchMap};
    final mine = patchMap[_OffersField.offers];
    final theirs = next.patchMap[_OffersField.offers];
    if (mine is ListPatchDelta<Offer> && theirs is ListPatchDelta<Offer>) {
      merged[_OffersField.offers] = mine.compose(theirs);
    } else if (theirs != null) {
      merged[_OffersField.offers] = theirs;
    }
    for (final field in <_OffersField>[
      _OffersField.scores,
      _OffersField.title,
    ]) {
      if (next.patchMap[field] != null) merged[field] = next.patchMap[field];
    }
    return _OffersPatch(merged);
  }

  @override
  _OffersPatch invert(_Offers before) {
    final field = patchMap.keys.first;
    return _OffersPatch(<_OffersField, dynamic>{
      field: switch (field) {
        _OffersField.offers => before.offers,
        _OffersField.scores => before.scores,
        _OffersField.title => before.title,
      },
    });
  }
}
