// Runtime round-trip for collection enums on the patch wire (#1002).
//
// `PolymorphicPatchEmitter` recursed into List/Map element types for every
// kind except an enum: a `List<Status>` element was carried as a raw enum
// instance (so `jsonEncode(toWire())` threw) and decoded through a plain
// `as<Status>` cast (so a wire name failed). `Enum` is a first-class recursive
// kind on both paths now, keyed by the field's `enumElementTypes` / `isEnum`
// metadata. PatchProbePatch is the emitter's golden output for exactly these
// shapes (test/golden/patch_golden_test.dart).

import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy.dart';

import 'fixtures/patch_contract.dart';

PatchProbe _base() => const PatchProbe(
  id: 'p1',
  title: 'ada',
  tags: ['a'],
  scores: {'a': 1},
  counts: {1: 1},
  status: PatchProbeStatus.active,
  address: ProbeAddress(street: 'Main', city: 'Springfield'),
);

/// The transport hop every wire payload must survive.
Map<String, Object?> _throughJson(Map<String, Object?> wire) =>
    jsonDecode(jsonEncode(wire)) as Map<String, Object?>;

PatchProbe _decode(Map<String, Object?> wire) =>
    PatchProbePatch.fromWire(_throughJson(wire)).getOrThrow().apply(_base());

void main() {
  group('collection enum patch wire (#1002)', () {
    test('List<enum> round-trips every member', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withStatuses(<PatchProbeStatus>[
          member,
        ]).toWire();
        expect(wire['statuses'], <Object?>[EnumName(member).name]);
        expect(_decode(wire).statuses, <PatchProbeStatus>[member]);
      }
    });

    test('Map<String, enum> round-trips every member', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withStatusLabels(
          <String, PatchProbeStatus>{'primary': member},
        ).toWire();
        expect(wire['statusLabels'], <String, Object?>{
          'primary': EnumName(member).name,
        });
        expect(_decode(wire).statusLabels, <String, PatchProbeStatus>{
          'primary': member,
        });
      }
    });

    test('Set<enum> round-trips every member', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withStatusSet(<PatchProbeStatus>{
          member,
        }).toWire();
        expect(wire['statusSet'], <Object?>[EnumName(member).name]);
        expect(_decode(wire).statusSet, <PatchProbeStatus>{member});
      }
    });

    test('Map<enum, V> KEY position round-trips every member', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withStatusKeys(
          <PatchProbeStatus, String>{member: 'v'},
        ).toWire();
        expect(wire['statusKeys'], <String, Object?>{
          EnumName(member).name: 'v',
        });
        expect(_decode(wire).statusKeys, <PatchProbeStatus, String>{
          member: 'v',
        });
      }
    });

    test('Enum? round-trips every member and a deliberate clear', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withOptionalStatus(member).toWire();
        expect(wire['optionalStatus'], EnumName(member).name);
        expect(_decode(wire).optionalStatus, member);
      }
      final clearWire = PatchProbePatch().withOptionalStatus(null).toWire();
      expect(clearWire.containsKey('optionalStatus'), isTrue);
      expect(clearWire['optionalStatus'], isNull);
      // Apply the clear to a NON-null value: asserting it on `_base()` (which
      // is already null) would pass even if the decode dropped the clear.
      final cleared = PatchProbePatch.fromWire(_throughJson(clearWire))
          .getOrThrow()
          .apply(_base().copyWith(optionalStatus: PatchProbeStatus.active));
      expect(cleared.optionalStatus, isNull);
    });

    test('nested one level deep round-trips every member', () {
      for (final member in PatchProbeStatus.values) {
        final wire = PatchProbePatch().withNestedStatuses(
          <String, List<PatchProbeStatus>>{
            'all': <PatchProbeStatus>[member, PatchProbeStatus.active],
          },
        ).toWire();
        expect(wire['nestedStatuses'], <String, Object?>{
          'all': <Object?>[
            EnumName(member).name,
            EnumName(PatchProbeStatus.active).name,
          ],
        });
        expect(_decode(wire).nestedStatuses, <String, List<PatchProbeStatus>>{
          'all': <PatchProbeStatus>[member, PatchProbeStatus.active],
        });
      }
    });

    test('an unknown wire name answers a BoundaryErr for the enum value', () {
      final result = PatchProbePatch.fromWire(<String, Object?>{
        'statuses': <Object?>['nope'],
      });
      expect(result, isA<BoundaryErr<PatchProbePatch>>());
      final violation =
          (result as BoundaryErr<PatchProbePatch>).violations.single;
      expect(violation.path, startsWith('/statuses'));
      // The enum is named by its constants; the actual names the bad value.
      expect(violation.expected, 'one of: active, paused');
      expect(violation.actual, contains('nope'));
    });
  });
}
