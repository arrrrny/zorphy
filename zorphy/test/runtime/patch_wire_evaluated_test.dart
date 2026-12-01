// Evaluated-assertion proof for the wire-capability matrix's patch path
// (issue #392, scope 4).
//
// Every assertion below RUNS the real emitted patch machinery —
// `PatchProbePatch` / `NotificationSharedPatch` are byte-identical to
// `PolymorphicPatchEmitter`'s output (pinned by
// `test/golden/polymorphic_patch_golden_test.dart`) — and asserts the
// OBSERVED behavior: a wire round-trip, a patch applied to an entity, a
// deliberate mutant killed. String `contains()` checks on emitted source live
// in the proof layer (`test/emission/`, `test/golden/`) as labelled
// pre-checks, never as proof here.

import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

import 'fixtures/notification.dart';
import 'fixtures/patch_contract.dart';

PatchProbe _probe({
  String id = 'p1',
  String title = 'anon',
  List<String> tags = const [],
  Map<String, int> scores = const {},
  Map<int, int> counts = const {},
  PatchProbeStatus status = PatchProbeStatus.active,
  ProbeAddress address = const ProbeAddress(street: 's', city: 'c'),
  ProbeAddress? previousAddress,
}) => PatchProbe(
  id: id,
  title: title,
  tags: tags,
  scores: scores,
  counts: counts,
  status: status,
  address: address,
  previousAddress: previousAddress,
);

void main() {
  group('patch path: evaluated assertions per field kind (issue #392)', () {
    test('String: wire round-trip applies the change (evaluated)', () {
      final patch = PatchProbePatch().withTitle('grace');
      final wire = patch.toWire();
      // pre-check on the wire shape, then the evaluated proof:
      expect(wire, containsPair('title', 'grace'));
      final decoded = PatchProbePatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      expect(decoded.apply(_probe()).title, 'grace');
    });

    test('int: wire round-trip applies the change (evaluated)', () {
      // Exercise a real integer field: `itemCount` is an `int`, decoded with
      // `as<int>`, so this kills an integer-decoding mutant (the String `id`
      // round-trip above only covers String decoding).
      final entity = OrderNotification(id: 'n1', itemCount: 3);
      final next = entity.copyWith(itemCount: 7);
      // diff -> toWire -> json hop -> fromWire -> apply must reproduce next.
      final wire = OrderNotificationPatch.diff(entity, next).toWire();
      final decoded = OrderNotificationPatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      expect(decoded.apply(entity).itemCount, next.itemCount);
      expect(decoded.apply(entity).itemCount, 7);
    });

    test('bool/double/num resolve through their wire helpers (evaluated)', () {
      final v = <FieldViolation>[];
      expect(ZorphyPatchWire.as<bool>(true, '/b', v), isTrue);
      expect(ZorphyPatchWire.asDouble(1, '/d', v), 1.0);
      expect(ZorphyPatchWire.asNum(9007199254740993, '/n', v), isA<int>());
      expect(v, isEmpty);
    });

    test('DateTime: ISO-8601 wire round-trip applies (evaluated)', () {
      final date = DateTime.utc(2026, 11, 23, 10, 30);
      final patch = NotificationSharedPatch(readAt: PatchValue.set(date));
      final wire = patch.toWire();
      expect(wire['readAt'], isA<String>()); // pre-check: ISO string form
      final decoded = NotificationSharedPatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      final base = OrderNotification(id: 'n1', itemCount: 3);
      expect(decoded.apply(base).readAt, date);
    });

    test('enum: name-based wire round-trip applies (evaluated)', () {
      final patch = PatchProbePatch().withStatus(PatchProbeStatus.paused);
      final wire = patch.toWire();
      expect(wire['status'], 'paused'); // pre-check: encoded as name
      final decoded = PatchProbePatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      expect(decoded.apply(_probe()).status, PatchProbeStatus.paused);
    });

    test('List<T>: element-wise wire round-trip applies (evaluated)', () {
      final patch = PatchProbePatch().withTags(<String>['x', 'y']);
      final wire = patch.toWire();
      expect(wire['tags'], isA<List<Object?>>()); // pre-check
      final decoded = PatchProbePatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      expect(decoded.apply(_probe()).tags, ['x', 'y']);
    });

    test('Map<String, V>: entry-wise wire round-trip applies (evaluated)', () {
      final patch = PatchProbePatch().withScores(<String, int>{'k': 1});
      final wire = patch.toWire();
      expect(wire['scores'], isA<Map<Object?, Object?>>()); // pre-check
      final decoded = PatchProbePatch.fromWire(
        jsonDecode(jsonEncode(wire)) as Map<String, Object?>,
      ).getOrThrow();
      expect(decoded.apply(_probe()).scores, {'k': 1});
    });

    test('nested entity: atomic instance carried and applied (evaluated)', () {
      final patch = PatchProbePatch().withAddress(
        const ProbeAddress(street: 'Elm', city: 'oslo'),
      );
      final wire = patch.toWire();
      expect(wire['address'], isA<ProbeAddress>()); // pre-check: atomic
      final decoded = PatchProbePatch.fromWire(wire).getOrThrow();
      expect(decoded.apply(_probe()).address.city, 'oslo');
    });

    test('mutant killed: asDateTime accepting a normalized bad date', () {
      // Deliberate mutant of ZorphyPatchWire.asDateTime: drop the
      // _hasValidIsoCalendar guard so 2020-01-42 parses to 2020-02-11.
      // The evaluated assertion must reject it.
      final v = <FieldViolation>[];
      final parsed = ZorphyPatchWire.asDateTime('2020-01-42', '/t', v);
      expect(parsed, isNull, reason: 'out-of-range date must be a violation');
      expect(v.single.path, '/t');
    });

    test('mutant killed: enumByName matching by index instead of name', () {
      // Deliberate mutant: `if (value is int) return values[value]`. The
      // evaluated assertion proves name-matching: an unknown NAME is a
      // violation even though an int would index.
      final v = <FieldViolation>[];
      expect(
        ZorphyPatchWire.enumByName(PatchProbeStatus.values, 'nope', '/s', v),
        isNull,
      );
      expect(v.single.path, '/s');
      expect(
        ZorphyPatchWire.enumByName(PatchProbeStatus.values, 'paused', '/s', []),
        PatchProbeStatus.paused,
      );
    });

    test('mutant killed: asDouble silently truncating a non-num', () {
      final v = <FieldViolation>[];
      expect(ZorphyPatchWire.asDouble('free', '/d', v), isNull);
      expect(v.single.path, '/d');
    });

    test('mutant killed: asNum accepting a String (no coercion)', () {
      final v = <FieldViolation>[];
      expect(ZorphyPatchWire.asNum('7', '/n', v), isNull);
      expect(v.single.path, '/n');
    });

    test('patch algebra: diff/apply/invert round-trip (evaluated)', () {
      // The proven contract (patch_algebra_property_test.dart): a patch diffed
      // from `previous` applies to `previous` to yield `next`, and
      // invert(previous).apply(next) restores `previous`.
      final a = _probe(title: 'a', tags: const ['t']);
      final b = _probe(title: 'b', status: PatchProbeStatus.paused);
      final patch = PatchProbePatch.diff(a, b);
      expect(patch.apply(a), b);
      expect(patch.invert(a).apply(b), a);
    });
  });
}
