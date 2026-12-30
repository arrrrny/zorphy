/// Member assembly: presence, JSON-Pointer paths, and the violation shapes a
/// rejected member produces (#838).
///
/// Part of `patch_wire.dart`; see [ZorphyPatchWire] for the facade these
/// bodies sit behind. A missing member and an explicit `null` are different
/// things here — only the second is a legal clear (#215).
part of '../patch_wire.dart';

/// Declares that [key] must be present in [map], reporting a violation at
/// `<path>/<key>`, with [key] escaped as one JSON Pointer token. See
/// [ZorphyPatchWire.requireMember].
bool _requireMember(
  Map<String, Object?> map,
  String key,
  String path,
  List<FieldViolation> violations,
) {
  if (map.containsKey(key)) return true;
  violations.add(
    FieldViolation(
      path: '$path/${_pointerToken(key)}',
      expected: 'member $key',
      actual: 'missing',
    ),
  );
  return false;
}

/// Re-paths [violations] under [path]. See [ZorphyPatchWire.prefix].
List<FieldViolation> _prefix(List<FieldViolation> violations, String path) =>
    violations
        .map(
          (violation) => FieldViolation(
            path: '$path${violation.path}',
            expected: violation.expected,
            actual: violation.actual,
            code: violation.code,
          ),
        )
        .toList();

/// Escapes [key] as one RFC 6901 JSON Pointer token. See
/// [ZorphyPatchWire.pointerToken].
///
/// A thin delegate over the canonical [zorphyPointerToken] in `patch.dart` —
/// the implementation lives in exactly one place; this private name exists so
/// the `patch_wire` parts (which cannot reach `patch.dart`'s top level by the
/// short name without an import they already have) keep calling one helper
/// (#1462).
String _pointerToken(Object? key) => zorphyPointerToken(key);

/// One field's value, unwrapping the explicit-set spelling. See
/// [ZorphyPatchWire.fieldValue].
Object? _fieldValue(
  Object? value,
  String path,
  List<FieldViolation> violations,
) => value is PatchWireSet ? value.value : value;
