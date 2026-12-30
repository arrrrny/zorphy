/// The op tables: the `switch (op['op'])` decode of a list or map delta (#838).
///
/// Part of `patch_wire.dart`; see [ZorphyPatchWire] for the facade these
/// bodies sit behind. A delta is all-or-nothing — one bad step nullifies the
/// whole field, because a delta that silently drops an operation is data loss
/// nobody sees.
part of '../patch_wire.dart';

/// The delta [raw] carries for a list field. See [ZorphyPatchWire.listDelta].
ListPatchDelta<E>? _listDelta<E>(
  Object? raw,
  String path,
  List<FieldViolation> violations,
  E? Function(Object? value, String path, List<FieldViolation> violations)
  decodeElement,
) {
  final before = violations.length;

  // A raw list (a fluent `with*` builder wrote the collection itself)
  // becomes one replaceAll: applying it produces the same list.
  if (raw is List) {
    final items = <E>[];
    for (var i = 0; i < raw.length; i++) {
      final elementBefore = violations.length;
      final decoded = decodeElement(raw[i], '$path/$i', violations);
      // A clean read of a nullable element answers null too. Track SUCCESS
      // with the violation count, never the decoded value (#215).
      if (violations.length == elementBefore) items.add(decoded as E);
    }
    if (violations.length != before) return null;
    return ListPatchDelta<E>(<ListPatchOp<E>>[
      ListPatchOp<E>.replaceAll(items),
    ]);
  }

  final map = _asObject(raw, path, violations);
  if (map == null) return null;
  final opsRaw = map[ZorphyPatchWire.opsKey];
  if (opsRaw is! List) {
    violations.add(
      FieldViolation(
        path: '$path/${ZorphyPatchWire.opsKey}',
        expected: 'List<Object?>',
        actual: _describe(opsRaw),
      ),
    );
    return null;
  }

  final ops = <ListPatchOp<E>>[];
  // replaceAll fixes the list length for every target; append/removeAt move
  // it, updateAt leaves it. While the length is known, an index that cannot
  // ever be valid is a decode violation — applying it would throw RangeError.
  int? knownLength;
  for (var i = 0; i < opsRaw.length; i++) {
    final opPath = '$path/${ZorphyPatchWire.opsKey}/$i';
    final op = _asObject(opsRaw[i], opPath, violations);
    if (op == null) continue;
    switch (op['op']) {
      case 'replaceAll':
        if (!_requireMember(op, 'items', opPath, violations)) continue;
        final itemsRaw = op['items'];
        if (itemsRaw is! List) {
          violations.add(
            FieldViolation(
              path: '$opPath/items',
              expected: 'List<Object?>',
              actual: _describe(itemsRaw),
            ),
          );
          continue;
        }
        final items = <E>[];
        for (var j = 0; j < itemsRaw.length; j++) {
          final elementBefore = violations.length;
          final decoded = decodeElement(
            itemsRaw[j],
            '$opPath/items/$j',
            violations,
          );
          if (violations.length == elementBefore) items.add(decoded as E);
        }
        ops.add(ListPatchOp<E>.replaceAll(items));
        knownLength = items.length;
      case 'append':
        if (!_requireMember(op, 'item', opPath, violations)) continue;
        final elementBefore = violations.length;
        final decoded = decodeElement(op['item'], '$opPath/item', violations);
        if (violations.length != elementBefore) continue;
        ops.add(ListPatchOp<E>.append(decoded as E));
        if (knownLength != null) knownLength = knownLength + 1;
      case 'removeAt':
        final index = _listIndex(op, opPath, knownLength, violations);
        if (index == null) continue;
        ops.add(ListPatchOp<E>.removeAt(index));
        if (knownLength != null) knownLength = knownLength - 1;
      case 'updateAt':
        final index = _listIndex(op, opPath, knownLength, violations);
        if (!_requireMember(op, 'item', opPath, violations)) continue;
        final elementBefore = violations.length;
        final decoded = decodeElement(op['item'], '$opPath/item', violations);
        if (violations.length != elementBefore) continue;
        if (index == null) continue;
        ops.add(ListPatchOp<E>.updateAt(index, decoded as E));
      case 'upsert':
        // An element-level upsert replaces when its index is in range and
        // appends when it equals the known length, so a known length stays
        // known: a replace keeps it, an append grows it by one. The index is
        // upper-bounded by the known length here — an index beyond it would
        // silently skip elements, so it is a decode violation (#1445). The
        // length is never cleared now, so every later step stays bounds-checked
        // (#846).
        final index = _upsertIndex(op, opPath, knownLength, violations);
        if (!_requireMember(op, 'value', opPath, violations)) continue;
        final elementBefore = violations.length;
        final decoded = decodeElement(op['value'], '$opPath/value', violations);
        if (violations.length != elementBefore) continue;
        if (index == null) continue;
        ops.add(ListPatchOp<E>.upsert(index, decoded as E, key: op['key']));
        if (knownLength != null) {
          knownLength = index < knownLength ? knownLength : knownLength + 1;
        }
      case 'remove':
        final index = _listIndex(op, opPath, knownLength, violations);
        if (index == null) continue;
        ops.add(ListPatchOp<E>.remove(index, key: op['key']));
        if (knownLength != null) knownLength = knownLength - 1;
      default:
        // The OP itself is the offending value, so the pointer the caller
        // must look at is the step, not a member inside it.
        violations.add(
          FieldViolation(
            path: opPath,
            expected: "one of: replaceAll, append, removeAt, updateAt, upsert, remove",
            actual: _describe(op['op']),
          ),
        );
    }
  }

  // All-or-nothing: a partial delta would silently drop the steps that
  // failed, and a patch that loses an operation is data loss nobody sees.
  if (violations.length != before) return null;
  return ListPatchDelta<E>(ops);
}

/// Reads an `index` member for a positional list step. See
/// [ZorphyPatchWire.listDelta].
int? _listIndex(
  Map<String, Object?> op,
  String opPath,
  int? knownLength,
  List<FieldViolation> violations,
) {
  if (!_requireMember(op, 'index', opPath, violations)) return null;
  final index = _as<int>(op['index'], '$opPath/index', violations);
  if (index == null) return null;
  if (index < 0 || (knownLength != null && index >= knownLength)) {
    violations.add(
      FieldViolation(
        path: '$opPath/index',
        expected: knownLength == null
            ? 'non-negative int'
            : 'int in 0..${knownLength - 1}',
        actual: _describe(index),
      ),
    );
    return null;
  }
  return index;
}

/// Reads an `index` for an `upsert` step, upper-bounded by [knownLength] when
/// it is known.
///
/// An upsert replaces in range and appends at `index == knownLength`, but an
/// index beyond a known length would silently skip elements, so it is a decode
/// violation (#1445). While the length is unknown there is no upper bound; the
/// index must still be a non-negative int.
int? _upsertIndex(
  Map<String, Object?> op,
  String opPath,
  int? knownLength,
  List<FieldViolation> violations,
) {
  if (!_requireMember(op, 'index', opPath, violations)) return null;
  final index = _as<int>(op['index'], '$opPath/index', violations);
  if (index == null) return null;
  if (index < 0 || (knownLength != null && index > knownLength)) {
    violations.add(
      FieldViolation(
        path: '$opPath/index',
        expected: knownLength == null
            ? 'non-negative int'
            : 'int in 0..$knownLength',
        actual: _describe(index),
      ),
    );
    return null;
  }
  return index;
}

/// The delta [raw] carries for a map field. See [ZorphyPatchWire.mapDelta].
MapPatchDelta<K, V>? _mapDelta<K, V>(
  Object? raw,
  String path,
  List<FieldViolation> violations, {
  required K? Function(
    Object? value,
    String path,
    List<FieldViolation> violations,
  )
  decodeKey,
  required V? Function(
    Object? value,
    String path,
    List<FieldViolation> violations,
  )
  decodeValue,
}) {
  final before = violations.length;

  // An envelope `{"ops": [...]}` — the form MapPatchDelta.toWire() emits —
  // decodes to its ops sequence, not to a replacement keyed 'ops' (#1445).
  // Mirrors _listDelta, which already accepts the wrapped form; a map without
  // the ops key stays a literal replacement, and replacements route through
  // mapValue rather than mapDelta.
  if (raw is Map && raw[ZorphyPatchWire.opsKey] is List) {
    raw = raw[ZorphyPatchWire.opsKey];
  }

  if (raw is Map) {
    final entries = <K, V>{};
    for (final entry in raw.entries) {
      final entryPath = '$path/${_pointerToken(entry.key)}';
      final entryBefore = violations.length;
      final key = decodeKey(entry.key, entryPath, violations);
      final value = decodeValue(entry.value, entryPath, violations);
      if (violations.length == entryBefore) {
        entries[key as K] = value as V;
      }
    }
    if (violations.length != before) return null;
    return MapPatchDelta<K, V>(<MapPatchOp<K, V>>[
      MapPatchOp<K, V>.replaceAll(entries),
    ]);
  }

  if (raw is! List) {
    _asObject(raw, path, violations);
    return null;
  }
  final opsRaw = raw;

  final ops = <MapPatchOp<K, V>>[];
  for (var i = 0; i < opsRaw.length; i++) {
    final opPath = '$path/$i';
    final op = _asObject(opsRaw[i], opPath, violations);
    if (op == null) continue;
    switch (op['op']) {
      case 'replaceAll':
        if (!_requireMember(op, 'entries', opPath, violations)) continue;
        final entriesRaw = op['entries'];
        if (entriesRaw is! Map) {
          violations.add(
            FieldViolation(
              path: '$opPath/entries',
              expected: 'Map<Object?, Object?>',
              actual: _describe(entriesRaw),
            ),
          );
          continue;
        }
        final entries = <K, V>{};
        for (final entry in entriesRaw.entries) {
          final entryPath = '$opPath/entries/${_pointerToken(entry.key)}';
          final entryBefore = violations.length;
          final key = decodeKey(entry.key, entryPath, violations);
          final value = decodeValue(entry.value, entryPath, violations);
          if (violations.length == entryBefore) {
            entries[key as K] = value as V;
          }
        }
        ops.add(MapPatchOp<K, V>.replaceAll(entries));
      case 'put':
        if (!_requireMember(op, 'key', opPath, violations) ||
            !_requireMember(op, 'value', opPath, violations)) {
          continue;
        }
        final keyBefore = violations.length;
        final key = decodeKey(op['key'], '$opPath/key', violations);
        final valueBefore = violations.length;
        final value = decodeValue(op['value'], '$opPath/value', violations);
        if (violations.length == keyBefore &&
            violations.length == valueBefore) {
          // A nullable V legitimately decodes to null; success is the
          // violation count, not the value (#215).
          ops.add(MapPatchOp<K, V>.put(key as K, value as V));
        }
      case 'remove':
        if (!_requireMember(op, 'key', opPath, violations)) continue;
        final keyBefore = violations.length;
        final key = decodeKey(op['key'], '$opPath/key', violations);
        if (violations.length == keyBefore && key != null) {
          ops.add(MapPatchOp<K, V>.remove(key));
        }
      default:
        violations.add(
          FieldViolation(
            path: opPath,
            expected: 'one of: replaceAll, put, remove',
            actual: _describe(op['op']),
          ),
        );
    }
  }

  if (violations.length != before) return null;
  return MapPatchDelta<K, V>(ops);
}

/// The delta [raw] carries for a set field. See [ZorphyPatchWire.setDelta].
///
/// A bare JSON array is a whole-value replacement (one [SetReplaceAll]); the
/// wrapped `{'ops': [...]}` envelope that [SetPatchDelta.toWire] emits is the
/// element-level delta. A set replacement is always an array and a delta always
/// an object, so the two shapes are unambiguous. All-or-nothing, like
/// [_listDelta]/[_mapDelta]: a single bad step nullifies the whole read.
SetPatchDelta<E>? _setDelta<E>(
  Object? raw,
  String path,
  List<FieldViolation> violations,
  E? Function(Object? value, String path, List<FieldViolation> violations)
  decodeElement,
) {
  final before = violations.length;

  // A bare array (a fluent `with*` builder wrote the set itself) becomes one
  // replaceAll: applying it produces the same set.
  if (raw is List) {
    final values = <E>[];
    for (var i = 0; i < raw.length; i++) {
      final elementBefore = violations.length;
      final decoded = decodeElement(raw[i], '$path/$i', violations);
      // A clean read of a nullable element answers null too. Track SUCCESS
      // with the violation count, never the decoded value (#215).
      if (violations.length == elementBefore) values.add(decoded as E);
    }
    if (violations.length != before) return null;
    return SetPatchDelta<E>(<SetPatchOp<E>>[
      SetPatchOp<E>.replaceAll(<E>{...values}),
    ]);
  }

  final map = _asObject(raw, path, violations);
  if (map == null) return null;
  final opsRaw = map[ZorphyPatchWire.opsKey];
  if (opsRaw is! List) {
    violations.add(
      FieldViolation(
        path: '$path/${ZorphyPatchWire.opsKey}',
        expected: 'List<Object?> (a set delta) or an array (a replacement)',
        actual: _describe(opsRaw),
      ),
    );
    return null;
  }

  final ops = <SetPatchOp<E>>[];
  for (var i = 0; i < opsRaw.length; i++) {
    final opPath = '$path/${ZorphyPatchWire.opsKey}/$i';
    final op = _asObject(opsRaw[i], opPath, violations);
    if (op == null) continue;
    switch (op['op']) {
      case 'replaceAll':
        if (!_requireMember(op, 'values', opPath, violations)) continue;
        final valuesRaw = op['values'];
        if (valuesRaw is! List) {
          violations.add(
            FieldViolation(
              path: '$opPath/values',
              expected: 'List<Object?>',
              actual: _describe(valuesRaw),
            ),
          );
          continue;
        }
        final values = <E>[];
        for (var j = 0; j < valuesRaw.length; j++) {
          final elementBefore = violations.length;
          final decoded = decodeElement(
            valuesRaw[j],
            '$opPath/values/$j',
            violations,
          );
          if (violations.length == elementBefore) values.add(decoded as E);
        }
        ops.add(SetPatchOp<E>.replaceAll(<E>{...values}));
      case 'add':
        if (!_requireMember(op, 'value', opPath, violations)) continue;
        final elementBefore = violations.length;
        final decoded = decodeElement(op['value'], '$opPath/value', violations);
        if (violations.length != elementBefore) continue;
        ops.add(SetPatchOp<E>.add(decoded as E));
      case 'remove':
        if (!_requireMember(op, 'value', opPath, violations)) continue;
        final elementBefore = violations.length;
        final decoded = decodeElement(op['value'], '$opPath/value', violations);
        if (violations.length != elementBefore) continue;
        ops.add(SetPatchOp<E>.remove(decoded as E));
      default:
        // The OP itself is the offending value, so the pointer the caller
        // must look at is the step, not a member inside it.
        violations.add(
          FieldViolation(
            path: opPath,
            expected: 'one of: replaceAll, add, remove',
            actual: _describe(op['op']),
          ),
        );
    }
  }

  // All-or-nothing: a partial delta would silently drop the steps that
  // failed, and a patch that loses an operation is data loss nobody sees.
  if (violations.length != before) return null;
  return SetPatchDelta<E>(ops);
}
