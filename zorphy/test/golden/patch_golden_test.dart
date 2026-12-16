import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

const _fixturePath = 'test/runtime/fixtures/patch_contract.dart';
const _startMarker = '// GOLDEN-PATCH-CONTRACT-START';
const _endMarker = '// GOLDEN-PATCH-CONTRACT-END';

List<NameTypeClassComment> _patchProbeFields() => [
  NameTypeClassComment('id', 'String', ''),
  NameTypeClassComment('title', 'String', ''),
  NameTypeClassComment('tags', 'List<String>', ''),
  NameTypeClassComment('scores', 'Map<String, int>', ''),
  NameTypeClassComment('counts', 'Map<int, int>', ''),
  NameTypeClassComment('status', 'PatchProbeStatus', '', isEnum: true),
  NameTypeClassComment('address', 'ProbeAddress', ''),
  NameTypeClassComment('previousAddress', 'ProbeAddress?', ''),
  NameTypeClassComment(
    'statuses',
    'List<PatchProbeStatus>',
    '',
    enumElementTypes: {'PatchProbeStatus'},
  ),
  NameTypeClassComment(
    'statusLabels',
    'Map<String, PatchProbeStatus>',
    '',
    enumElementTypes: {'PatchProbeStatus'},
  ),
  NameTypeClassComment(
    'statusSet',
    'Set<PatchProbeStatus>',
    '',
    enumElementTypes: {'PatchProbeStatus'},
  ),
  NameTypeClassComment('optionalStatus', 'PatchProbeStatus?', '', isEnum: true),
  NameTypeClassComment(
    'nestedStatuses',
    'Map<String, List<PatchProbeStatus>>',
    '',
    enumElementTypes: {'PatchProbeStatus'},
  ),
  NameTypeClassComment(
    'statusKeys',
    'Map<PatchProbeStatus, String>',
    '',
    enumElementTypes: {'PatchProbeStatus'},
  ),
  NameTypeClassComment(
    'offers',
    'List<ProbeOffer>',
    '',
    elementKey: 'principalKey',
  ),
  // The wire-capability closure (#1115) gave Duration, Uint8List and Uri a
  // JSON-safe wire form, so the runtime fixture carries their patch fields;
  // the probe list must mirror it for the byte-for-byte comparison.
  NameTypeClassComment('duration', 'Duration?', ''),
  NameTypeClassComment('bytes', 'Uint8List?', ''),
  NameTypeClassComment('link', 'Uri?', ''),
];

String _fixturePatchRegion() {
  final source = File(_fixturePath).readAsStringSync();
  final start = source.indexOf(_startMarker);
  final end = source.indexOf(_endMarker);
  expect(
    start,
    greaterThanOrEqualTo(0),
    reason: 'fixture must carry $_startMarker',
  );
  expect(
    end,
    greaterThanOrEqualTo(0),
    reason: 'fixture must carry $_endMarker',
  );
  return source.substring(start + _startMarker.length, end).trim();
}

void main() {
  group('v3 standalone patch golden', () {
    test('emitted patch matches the runtime fixture byte for byte', () {
      final emitted = PolymorphicPatchEmitter().emitStandalone(
        name: 'PatchProbe',
        fields: _patchProbeFields(),
      );
      expect(emitted.trim(), _fixturePatchRegion());
    });

    test('emits the v3 algebra and atomic collection surface', () {
      final emitted = PolymorphicPatchEmitter().emitStandalone(
        name: 'PatchProbe',
        fields: _patchProbeFields(),
      );

      expect(emitted, contains('static PatchProbePatch diff('));
      expect(emitted, contains('if (identical(previous, next))'));
      expect(
        emitted,
        contains('PatchProbe apply(covariant PatchProbe target)'),
      );
      expect(emitted, contains('if (isEmpty) return target;'));
      expect(emitted, contains('PatchProbePatch compose('));
      expect(emitted, contains('PatchProbePatch invert(PatchProbe before)'));
      expect(emitted, contains('Map<String, Object?> toWire()'));
      expect(emitted, contains('PatchProbePatch withTags(List<String> value)'));
      expect(emitted, isNot(contains('PatchBase')));
      expect(emitted, isNot(contains('PatchNested')));
      // Both collection shapes are pinned: a keyed list and every map carry an
      // element delta, while an unkeyed primitive list keeps the wholesale
      // replacement (#1001).
      expect(emitted, contains('MapPatchDelta.diff(previous.scores'));
      expect(
        RegExp(r'ListPatchDelta\.diffKeyed').allMatches(emitted).length,
        1,
        reason: 'only the keyed offers list is element-diffed',
      );
      expect(
        emitted,
        contains('PatchValue<List<String>>.set(next.tags)'),
        reason: 'a list of primitives keeps the wholesale replacement',
      );
      expect(emitted, isNot(contains('StringBuffer')));
      expect(emitted, isNot(contains('generatePatch')));
    });

    test('a fieldless entity still emits a usable v3 patch', () {
      final emitted = PolymorphicPatchEmitter().emitStandalone(
        name: 'Marker',
        fields: const [],
      );
      expect(
        emitted,
        contains('final class MarkerPatch implements ZorphyPatch<Marker>'),
      );
      expect(emitted, contains('Marker apply(covariant Marker target)'));
    });
  });
}
