/// The small source scanner the variant rewriter uses.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// Builds a `Variant.fromTrusted(...)` call from a source `$Variant(...)`.
/// Named arguments are kept verbatim; positional ones bind to the target
/// field of the same position; required fields the source omitted are
/// supplied from their own field-formal defaults (#291).
String _retargetVariantCall(
  String name,
  String typeArgs,
  String args,
  List<PolymorphicField> fields,
) {
  final pieces = _splitArgs(args);
  final forwarded = <String>[];
  final supplied = <String>{};
  var positionalIndex = 0;
  for (final piece in pieces) {
    final named = _namedArgTarget(piece);
    if (named != null) {
      forwarded.add(piece);
      supplied.add(named);
      continue;
    }
    final targetName = positionalIndex < fields.length
        ? fields[positionalIndex].name
        : piece.trim();
    if (positionalIndex < fields.length) positionalIndex++;
    forwarded.add('$targetName: ${piece.trim()}');
    supplied.add(targetName);
  }
  for (final field in fields) {
    if (field.isNullable ||
        field.constructorDefault == null ||
        supplied.contains(field.name)) {
      continue;
    }
    forwarded.add(
      '${field.name}: '
      '${_defaultOrReject(field.constructorDefault!, name, field.name, field.staticMemberNames)}',
    );
  }
  return '$name$typeArgs.fromTrusted(${forwarded.join(', ')})';
}

/// Splits an argument list at top-level commas. Nested `(`, `[` and `{`
/// groups (and string literals/comments) are copied without splitting.
List<String> _splitArgs(String args) {
  final pieces = <String>[];
  var start = 0;
  var depth = 0;
  var i = 0;
  while (i < args.length) {
    final stringEnd = _stringLiteralEnd(args, i);
    if (stringEnd != null) {
      i = stringEnd;
      continue;
    }
    final c = args.codeUnitAt(i);
    if (c == 0x28 /* ( */ || c == 0x5b /* [ */ || c == 0x7b /* { */ ) {
      depth++;
    } else if (c == 0x29 /* ) */ || c == 0x5d /* ] */ || c == 0x7d /* } */ ) {
      depth--;
    } else if (c == 0x2c /* , */ && depth == 0) {
      pieces.add(args.substring(start, i));
      start = i + 1;
    }
    i++;
  }
  final tail = args.substring(start);
  if (tail.trim().isNotEmpty || pieces.isNotEmpty) pieces.add(tail);
  return pieces;
}

/// The field name of a named argument (`message: expr` -> `message`), or
/// `null` for a positional expression. A ternary's `:` is not a named
/// argument because the text before it is not a bare identifier.
String? _namedArgTarget(String piece) {
  final colon = piece.indexOf(':');
  if (colon < 1) return null;
  final lhs = piece.substring(0, colon).trim();
  if (lhs.isEmpty) return null;
  for (final unit in lhs.codeUnits) {
    if (!_isIdentifierPart(unit)) return null;
  }
  return lhs;
}
