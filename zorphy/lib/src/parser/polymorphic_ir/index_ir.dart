part of '../polymorphic_ir.dart';

final class ZorphyIndexIr {
  /// The declared index name, or `null` for the joined-field-name default.
  final String? name;

  /// The ordered component field names.
  final List<String> fields;

  /// Whether the index enforces tuple uniqueness.
  final bool unique;

  /// Whether the annotation declared a component that is not a `Symbol`.
  ///
  /// The parser keeps the valid components and flags the rest here instead of
  /// dropping them silently: an index that narrowed to a subset of what the
  /// user wrote (or to nothing at all) would otherwise emit a tuple that is
  /// not the declared one, with no diagnostic (issue #996).
  final bool malformed;

  const ZorphyIndexIr({
    this.name,
    required this.fields,
    this.unique = false,
    this.malformed = false,
  });

  /// The effective Dart member name: the declared name, or the camel-joined
  /// component names (`sellerId` + `channel` -> `sellerIdChannel`).
  String get effectiveName {
    final declared = name;
    if (declared != null && declared.isNotEmpty) return declared;
    if (fields.isEmpty) return '';
    final buffer = StringBuffer(fields.first);
    for (final field in fields.skip(1)) {
      buffer
        ..write(field.isEmpty ? '' : field[0].toUpperCase())
        ..write(field.isEmpty ? '' : field.substring(1));
    }
    return buffer.toString();
  }
}

/// One node of a polymorphic hierarchy.
///
/// A node keeps BOTH names: [className] is the declared identifier
/// (`$UiNode`, `$$UiNode`), and [cleanName] is the generated class name
/// (`UiNode`) — the same split `ClassMetadata` uses, so emitters read the
/// field they need without re-deriving it.
