/// Static naming helpers.
///
/// Part of `entity_descriptor_generator.dart`; see the facade.
part of '../entity_descriptor_generator.dart';

/// A Dart member identifier for [raw]: non-alphanumerics split camel words,
/// and a leading digit or a Dart keyword is prefixed with `_`.
///
/// The keyword guard matters: a declared index name (`@ZorphyIndex(#x,`
/// `name: 'class')`) would otherwise emit `static const ZorphyIndex<T> class = …`,
/// which is invalid Dart and fails in the GENERATED file rather than
/// at the annotation (issue #996).
String _indexIdentifier(String raw) {
  final words = raw
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return 'index';
  // Camel-case by folding a LIST of words, never by assembling the
  // identifier into a `StringBuffer`: `lib/src/emission/**` is gated
  // zero-`StringBuffer` by `test/audit/source_emitter_stringbuffer_audit_test`
  // (AGENTS.md §3.1), and the emitted bytes are identical either way.
  var identifier = <String>[
    words.first,
    for (final word in words.skip(1))
      '${word[0].toUpperCase()}${word.substring(1)}',
  ].join();
  if (RegExp(r'^[0-9]').hasMatch(identifier) ||
      Keyword.keywords.containsKey(identifier)) {
    identifier = '_$identifier';
  }
  return identifier;
}

String _pascal(String value) =>
    value.isEmpty ? value : '${value[0].toUpperCase()}${value.substring(1)}';
