/// Checked casts for composite field types (issue #148).
///
/// Part of `helpers.dart`; see the facade for the shared emission utilities.
part of '../helpers.dart';

/// Parsed shape of a `List<Map<...>>` field type (issue #148): the
/// declared Map element type and whether the list itself is nullable.
class ListMapFieldType {
  final String elementType;
  final bool isNullable;
  const ListMapFieldType(this.elementType, this.isNullable);
}

/// Parses [type] (already dollar-stripped) as `List<Map<...>>` /
/// `List<Map<...>>?`. Returns null for any other shape.
///
/// Only these composite list fields need the checked element-wise
/// conversion: a hard list-level cast fails on raw JSON payloads, whose
/// list arrives as `List<dynamic>` with `Map<String, dynamic>` elements
/// (issue #148).
ListMapFieldType? parseListMapFieldType(String type) {
  var t = type.trim();
  final isNullable = t.endsWith('?');
  if (isNullable) t = t.substring(0, t.length - 1).trim();
  if (!t.startsWith('List<') || !t.endsWith('>')) return null;
  final element = t.substring('List<'.length, t.length - 1).trim();
  if (element != 'Map' && !element.startsWith('Map<')) return null;
  return ListMapFieldType(element, isNullable);
}

/// Whether a cast to [type] can narrow the static type of its operand.
///
/// A cast to a TOP type never can: every expression is already assignable to
/// `Object?`, so `value as Object?` is a no-op that `dart analyze
/// --fatal-infos` reports as `unnecessary_cast` on the generated part
/// (arrrrny/zorphy#1152).
bool castCanNarrow(String type) => type.trim() != 'Object?';

/// [expr] cast to [type], or [expr] unchanged when the cast cannot narrow.
///
/// Every emission site that casts a widened `Object?` value back to a field's
/// declared type goes through this, so a top-typed target never emits the
/// redundant `as Object?`.
String narrowingCast(String expr, String type) =>
    castCanNarrow(type) ? '$expr as $type' : expr;

/// [expr] cast to [type] at a site where a preceding `== null` check has
/// already promoted [expr] to non-null.
///
/// The promotion gives the operand the static type `Object`, so a cast to the
/// non-nullable top type `Object` cannot narrow and `dart analyze
/// --fatal-infos` reports it as `unnecessary_cast` on the generated part
/// (arrrrny/zorphy#1160). Every other target still narrows and keeps its cast,
/// unlike [narrowingCast], which is for unpromoted sites.
String promotedCast(String expr, String type) =>
    type.trim() == 'Object' ? expr : narrowingCast(expr, type);

/// [expr] cast to [targetType] at the `PatchValue` carrier written into
/// `copyWith`.
///
/// The carrier holds the patch field's own declared type [carrierType] (its
/// concrete spelling), so `valueOrNull` is already `V?`, and a nullable
/// field's `copyWith` parameter is the `Object?` sentinel that distinguishes
/// an omitted argument from an explicit `null` (see the `copyWith` contract in
/// `polymorphic_patch_emitter.dart`). A cast to a NULLABLE [targetType] that
/// equals [carrierType] therefore cannot narrow: `dart analyze --fatal-infos`
/// reports it as `unnecessary_cast` on the generated part
/// (arrrrny/zorphy#1236).
///
/// A nullable [targetType] that DIFFERS from [carrierType] still narrows: a
/// leaf that covariant-narrows an inherited nullable field
/// (`$Animal? pet` -> `$Dog? pet`) makes the target's public `copyWith` take
/// `Dog?` while `valueOrNull` stays `Animal?` (arrrrny/zorphy#1237). A
/// non-nullable target narrows `V?` -> `T` in every case and keeps its cast.
String copyWithCarrierCast(
  String expr, {
  required String carrierType,
  required String targetType,
}) => targetType.trim().endsWith('?') && targetType.trim() == carrierType.trim()
    ? expr
    : narrowingCast(expr, targetType);

/// Emission for the cast applied when [expr] is assigned to a field of
/// type [fieldType].
///
/// For `List<Map<...>>` fields (issue #148) emits json_serializable's
/// checked element-wise conversion instead of a hard cast that throws a
/// TypeError on raw JSON payloads, in two layers:
///
/// - A fast path keeps the value when its runtime type already matches
///   the declared field type — the old hard cast's O(1),
///   identity-preserving behavior for the common typed call path.
/// - Otherwise each element is converted entry-wise to the declared Map
///   element type (`Map<K, V>.from`): decoded JSON entries are
///   `Map<String, dynamic>`, so a hard element cast
///   `e as Map<String, String>` throws even when every value already
///   carries the declared type. Entries with the declared runtime type
///   pass through untouched; non-convertible entries still fail with
///   the same TypeError class as the old cast.
///
/// Nullability is preserved: a nullable field still yields a
/// `List<Map<...>>?`-typed expression, but the false branch casts to the
/// NON-nullable `List<dynamic>` and uses plain `.` chains — the `is …?`
/// fast path already accepts null, so that branch is only reached when the
/// value is not null, and a `?.` there is `invalid_null_aware_operator`
/// (issue #209). Any other type keeps the plain hard cast.
String fieldCastExpression(String expr, String fieldType) {
  final listMap = parseListMapFieldType(fieldType);
  if (listMap == null) return narrowingCast(expr, fieldType);
  // The `is …?` fast path returns null for a null value on BOTH spellings,
  // so the conversion branch below is only ever reached with a non-null
  // receiver and must not carry a null-aware chain (issue #209).
  const outer = 'List<dynamic>';
  const chain = '.';
  final element = listMap.elementType;
  final elemExpr =
      'e is $element ? e : $element.from(e as Map<dynamic, dynamic>)';
  final checked =
      '($expr as $outer)$chain map((e) => $elemExpr)$chain toList()';
  // Parenthesized: the patch-merge arms embed this whole expression in
  // the THEN branch of another conditional, and a conditional must not
  // appear there unparenthesized.
  return '($expr is $fieldType ? $expr : $checked)';
}
