import 'dart:io';

import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';

void main() {
  final emitted = PolymorphicPatchEmitter().emitStandalone(
    name: 'PatchProbe',
    fields: [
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
      NameTypeClassComment(
        'optionalStatus',
        'PatchProbeStatus?',
        '',
        isEnum: true,
      ),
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
      NameTypeClassComment('duration', 'Duration?', ''),
      NameTypeClassComment('bytes', 'Uint8List?', ''),
      NameTypeClassComment('link', 'Uri?', ''),
    ],
  );
  final fixture = File('test/runtime/fixtures/patch_contract.dart');
  final source = fixture.readAsStringSync();
  const startMarker = '// GOLDEN-PATCH-CONTRACT-START';
  const endMarker = '// GOLDEN-PATCH-CONTRACT-END';
  final start = source.indexOf(startMarker);
  final end = source.indexOf(endMarker);
  if (start < 0 || end < 0) {
    throw StateError('patch contract fixture markers are missing');
  }
  fixture.writeAsStringSync(
    '${source.substring(0, start)}$startMarker\n'
    '${emitted.trim()}\n'
    '${source.substring(end)}',
  );
}
