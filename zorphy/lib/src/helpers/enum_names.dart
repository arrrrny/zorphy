/// Enum member naming and enum property emission (issue #313).
///
/// Part of `helpers.dart`; see the facade for the shared emission utilities.
part of '../helpers.dart';

/// Dart enum members that collide with the implicit enum members and cannot be
/// used as a constant name in an enum declaration (issue #313).
const Set<String> _reservedEnumMemberNames = {'values', 'index', 'name'};

/// Returns a safe enum member name for [fieldName], escaping names that would
/// collide with the implicit enum members (`values`, `index`, `name`).
String enumMemberName(String fieldName) {
  final base = fieldName.startsWith('_') ? fieldName.substring(1) : fieldName;
  return _reservedEnumMemberNames.contains(base) ? '${base}_' : base;
}
