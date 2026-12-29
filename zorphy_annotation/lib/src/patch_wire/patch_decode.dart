/// The patch envelope: the keys that let a receiver pick a patch class before
/// it reads a single field (#838).
///
/// Part of `patch_wire.dart`; see [ZorphyPatchWire] for the facade these
/// bodies sit behind. A bare `toWire()` map and an envelope are both accepted,
/// so a transport that already knows the patch kind is never forced through a
/// wrapper it does not need.
part of '../patch_wire.dart';

/// The `patchKind` [raw] carries. See [ZorphyPatchWire.patchKindOf].
String? _patchKindOf(Map<String, Object?> raw) {
  final kind = raw[ZorphyPatchWire.patchKindKey];
  return kind is String ? kind : null;
}

/// The `entityType` [raw] carries. See [ZorphyPatchWire.entityTypeOf].
String? _entityTypeOf(Map<String, Object?> raw) {
  final type = raw[ZorphyPatchWire.entityTypeKey];
  return type is String ? type : null;
}

/// The `principalKey` [raw] carries. See [ZorphyPatchWire.principalKeyOf].
Object? _principalKeyOf(Map<String, Object?> raw) =>
    raw[ZorphyPatchWire.principalKeyKey];

/// The patch ops [raw] carries. See [ZorphyPatchWire.opsOf].
Map<String, Object?>? _opsOf(
  Map<String, Object?> raw,
  String path,
  List<FieldViolation> violations,
) {
  // All four reserved envelope keys mark an envelope (#1445); recognizing only
  // patchKind/ops ignored entityType/principalKey and misread a partial
  // envelope as a bare patch map.
  final isEnvelope = ZorphyPatchWire.reservedEnvelopeKeys.any(raw.containsKey);
  if (!isEnvelope) {
    return raw;
  }
  if (!raw.containsKey(ZorphyPatchWire.opsKey)) {
    violations.add(
      FieldViolation(
        path: '$path/${ZorphyPatchWire.opsKey}',
        expected: 'Map<String, Object?>',
        actual: _describe(null),
      ),
    );
    return null;
  }
  return _asObject(
    raw[ZorphyPatchWire.opsKey],
    '$path/${ZorphyPatchWire.opsKey}',
    violations,
  );
}

/// The path prefix a field read sits under. See [ZorphyPatchWire.opsPathOf].
String _opsPathOf(Map<String, Object?> raw) =>
    ZorphyPatchWire.reservedEnvelopeKeys.any(raw.containsKey)
    ? '/${ZorphyPatchWire.opsKey}'
    : '';
