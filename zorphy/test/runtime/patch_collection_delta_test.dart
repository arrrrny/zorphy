// Element-level collection deltas through the emitted patch surface (#1001).
//
// `PatchProbePatch` in `fixtures/patch_contract.dart` is the golden's
// byte-for-byte mirror of the emitter output, so these tests exercise what the
// emitter generates: a keyed `List<ProbeOffer>` diffs through
// `ListPatchDelta.diffKeyed`, a `Map` through `MapPatchDelta.diff`, and the
// delta arm travels through apply, compose, invert and the wire codec.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

import 'fixtures/patch_contract.dart';

PatchProbe _probe({List<ProbeOffer>? offers}) => PatchProbe(
  id: 'p1',
  title: 'ada',
  tags: const ['a'],
  scores: const {'a': 1},
  counts: const {1: 1},
  status: PatchProbeStatus.active,
  address: const ProbeAddress(street: 'Main', city: 'Springfield'),
  offers: offers ?? const <ProbeOffer>[],
);

List<ProbeOffer> _offers({int changed = -1, int price = 0}) => <ProbeOffer>[
  for (var i = 0; i < 200; i++)
    ProbeOffer(id: 'offer-$i', price: i == changed ? price : i),
];

void main() {
  group('keyed list deltas (#1001)', () {
    test('one changed price on 200 offers encodes one element operation', () {
      final previous = _probe(offers: _offers());
      final next = _probe(offers: _offers(changed: 42, price: 999));

      final patch = PatchProbePatch.diff(previous, next);
      final delta = patch.offers.deltaOrNull! as ListPatchDelta<ProbeOffer>;

      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<ListUpsert<ProbeOffer>>());
      expect((delta.ops.single as ListUpsert<ProbeOffer>).index, 42);
      expect(patch.offers.changedPaths, {'/offer-42'});
      expect(patch.changedPaths, {'/offers/offer-42'});
    });

    test('apply reproduces the next entity exactly', () {
      final previous = _probe(offers: _offers());
      final next = _probe(offers: _offers(changed: 42, price: 999));

      expect(PatchProbePatch.diff(previous, next).apply(previous), next);
    });

    test('fromWire(toWire()) round-trips the delta', () {
      final previous = _probe(offers: _offers());
      final next = _probe(offers: _offers(changed: 42, price: 999));
      final patch = PatchProbePatch.diff(previous, next);

      final decoded = PatchProbePatch.fromWire(patch.toWire());

      expect(decoded.valueOrNull, isNotNull);
      expect(decoded.valueOrNull!.offers.isDelta, isTrue);
      expect(decoded.valueOrNull!.apply(previous), next);
    });

    test('invert restores the previous entity', () {
      final previous = _probe(offers: _offers());
      final next = _probe(offers: _offers(changed: 42, price: 999));
      final patch = PatchProbePatch.diff(previous, next);

      expect(patch.invert(previous).apply(patch.apply(previous)), previous);
    });

    test('two cross-element deltas compose without a conflict', () {
      final base = _probe(offers: _offers());
      final a = PatchProbePatch.diff(
        base,
        _probe(offers: _offers(changed: 7, price: 700)),
      );
      final b = PatchProbePatch.diff(
        base,
        _probe(offers: _offers(changed: 42, price: 4200)),
      );

      expect(a.conflictingPaths(b), isEmpty);
      final applied = a.compose(b).apply(base);
      expect(applied.offers[7].price, 700);
      expect(applied.offers[42].price, 4200);
    });

    test('two deltas on the same element report the conflicting pointer', () {
      final base = _probe(offers: _offers());
      final a = PatchProbePatch.diff(
        base,
        _probe(offers: _offers(changed: 42, price: 700)),
      );
      final b = PatchProbePatch.diff(
        base,
        _probe(offers: _offers(changed: 42, price: 4200)),
      );

      expect(a.conflictingPaths(b), {'/offers/offer-42'});
    });

    test('a whole-list replacement conflicts with an edit beneath it', () {
      final base = _probe(offers: _offers());
      final whole = PatchProbePatch().withOffers(const <ProbeOffer>[
        ProbeOffer(id: 'x', price: 1),
      ]);
      final element = PatchProbePatch.diff(
        base,
        _probe(offers: _offers(changed: 42, price: 700)),
      );

      expect(whole.offers.isSet, isTrue);
      expect(element.offers.isDelta, isTrue);
      expect(whole.conflictingPaths(element), {'/offers'});
    });
  });

  group('map deltas (#1001)', () {
    test('different keys compose, the same key conflicts', () {
      final base = _probe().copyWith(scores: const {'a': 1, 'b': 2});
      final a = PatchProbePatch.diff(
        base,
        base.copyWith(scores: const {'a': 9, 'b': 2}),
      );
      final b = PatchProbePatch.diff(
        base,
        base.copyWith(scores: const {'a': 1, 'b': 8}),
      );

      expect(a.conflictingPaths(b), isEmpty);
      expect(a.compose(b).apply(base).scores, {'a': 9, 'b': 8});

      final same = PatchProbePatch.diff(
        base,
        base.copyWith(scores: const {'a': 7, 'b': 2}),
      );
      expect(a.conflictingPaths(same), {'/scores/a'});
    });
  });

  group('set deltas (#1462)', () {
    test('a set element change diffs to a SetPatchDelta and round-trips', () {
      PatchProbe _withSet(Set<PatchProbeStatus> set) => PatchProbe(
        id: 'p1',
        title: 'ada',
        tags: const ['a'],
        scores: const {'a': 1},
        counts: const {1: 1},
        status: PatchProbeStatus.active,
        address: const ProbeAddress(street: 'Main', city: 'Springfield'),
        offers: const <ProbeOffer>[],
        statusSet: set,
      );
      final previous = _withSet({PatchProbeStatus.active});
      final next = _withSet({PatchProbeStatus.active, PatchProbeStatus.paused});

      final patch = PatchProbePatch.diff(previous, next);
      final delta =
          patch.statusSet.deltaOrNull! as SetPatchDelta<PatchProbeStatus>;
      expect(delta.ops, hasLength(1));
      expect(delta.ops.single, isA<SetAdd<PatchProbeStatus>>());
      // apply reproduces the next entity exactly
      expect(patch.apply(previous), next);
      // element-level changedPaths under the field, not the collection root
      expect(patch.changedPaths, hasLength(1));
      expect(patch.changedPaths.single, startsWith('/statusSet/'));
      expect(patch.changedPaths, isNot(contains('/statusSet')));
      // the emitted patch round-trips through the wire and still applies
      final decoded = PatchProbePatch.fromWire(patch.toWire()).getOrThrow();
      expect(decoded.apply(previous), next);
    });
  });
}
