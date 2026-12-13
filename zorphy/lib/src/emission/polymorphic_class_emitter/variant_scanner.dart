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

int _endOfLineComment(String s, int i) {
  while (i < s.length && s.codeUnitAt(i) != 0x0a) {
    i++;
  }
  return i;
}

int _endOfBlockComment(String s, int i) {
  while (i + 1 < s.length) {
    if (s.codeUnitAt(i) == 0x2a && s.codeUnitAt(i + 1) == 0x2f) return i + 2;
    i++;
  }
  return s.length;
}

/// Index just past the string literal beginning at [i], or `null` when [i]
/// does not start one. Handles raw (`r`/`R`) prefixes, single/double quotes,
/// triple quotes and backslash escapes. An unterminated literal is copied to
/// the end verbatim — fail closed, never a half-rewritten body.
int? _stringLiteralEnd(String s, int i) {
  var start = i;
  var raw = false;
  final first = s.codeUnitAt(i);
  if ((first == 0x72 /* r */ || first == 0x52 /* R */ ) &&
      i + 1 < s.length &&
      (i == 0 || !_isIdentifierPart(s.codeUnitAt(i - 1)))) {
    final next = s.codeUnitAt(i + 1);
    if (next == 0x27 || next == 0x22) {
      raw = true;
      start = i + 1;
    }
  }
  final quote = s.codeUnitAt(start);
  if (quote != 0x27 && quote != 0x22) return null;
  if (!raw && start > 0 && _isIdentifierPart(s.codeUnitAt(start - 1))) {
    return null;
  }

  final triple =
      start + 2 < s.length &&
      s.codeUnitAt(start + 1) == quote &&
      s.codeUnitAt(start + 2) == quote;
  var j = start + (triple ? 3 : 1);
  while (j < s.length) {
    final c = s.codeUnitAt(j);
    if (!raw && c == 0x5c /* \ */ ) {
      j += 2;
      continue;
    }
    if (c == quote) {
      if (!triple) return j + 1;
      if (j + 2 < s.length &&
          s.codeUnitAt(j + 1) == quote &&
          s.codeUnitAt(j + 2) == quote) {
        return j + 3;
      }
    }
    j++;
  }
  return s.length;
}

bool _isIdentifierPart(int code) =>
    (code >= 0x41 && code <= 0x5a) || // A-Z
    (code >= 0x61 && code <= 0x7a) || // a-z
    (code >= 0x30 && code <= 0x39) || // 0-9
    code == 0x5f || // _
    code == 0x24; // $

bool _isIdentifierStart(int code) =>
    (code >= 0x41 && code <= 0x5a) || // A-Z
    (code >= 0x61 && code <= 0x7a) || // a-z
    code == 0x5f || // _
    code == 0x24; // $

/// Whether a forwarded leaf default [code] names something the union
/// factory cannot resolve in its own scope — a reference to one of the
/// leaf's own static members ([staticNames], e.g. `static const defaultP`,
/// which the generated leaf does NOT re-declare) or a reference qualified
/// with the leaf's own lowered name (`B.defaultP`). Literals (`'bp'`, `1`,
/// `true`, `null`), library-level constants (`kDefault`, visible in the
/// generated shared part), and references to OTHER library-scope types
/// (`SomeEnum.value`) resolve unchanged and are allowed.
bool _referencesOwnStatic(
  String code,
  String selfLowered,
  Set<String> staticNames,
) {
  if (staticNames.isEmpty) return false;
  final text = _codeOnly(code);
  var i = 0;
  while (i < text.length) {
    if (!_isIdentifierStart(text.codeUnitAt(i))) {
      i++;
      continue;
    }
    final start = i;
    while (i < text.length && _isIdentifierPart(text.codeUnitAt(i))) {
      i++;
    }
    final token = text.substring(start, i);
    if (!staticNames.contains(token)) continue;
    // A qualified reference (`Other.token`) is another type's member; only
    // this class's own name makes it OURS. A bare token is always a
    // reference to the static. Scanning every token (not just a bare or
    // leading-qualified whole expression) is what catches a compound
    // default like `fallback + 1` (review finding on #1022).
    var j = start - 1;
    while (j >= 0 && _isSpace(text.codeUnitAt(j))) {
      j--;
    }
    if (j < 0 || text.codeUnitAt(j) != 0x2e /* . */ ) return true;
    var k = j - 1;
    while (k >= 0 && _isSpace(text.codeUnitAt(k))) {
      k--;
    }
    final qualifierEnd = k + 1;
    while (k >= 0 && _isIdentifierPart(text.codeUnitAt(k))) {
      k--;
    }
    if (text.substring(k + 1, qualifierEnd) == selfLowered) return true;
  }
  return false;
}

bool _isSpace(int code) =>
    code == 0x20 || code == 0x09 || code == 0x0a || code == 0x0d;

/// [source] with string-literal contents and comments blanked to spaces, so
/// the identifier detectors see CODE only.
///
/// `$Tier.` inside `r'$Tier.'` and a `fallback` inside a comment are prose;
/// treating them as references dropped a valid default (or refused one that
/// resolves). The offsets are preserved, so a token scan over the result
/// indexes the original expression's identifiers exactly.
String _codeOnly(String source) {
  // Blanked in place in the code-unit buffer rather than appended to a
  // `StringBuffer`: this emitter's zero-`StringBuffer` gate is what keeps the
  // class body on `code_builder`, and a scanner is no exception to it.
  final units = source.codeUnits.toList();
  var i = 0;
  while (i < source.length) {
    int? blankEnd;
    if (source.codeUnitAt(i) == 0x2f /* / */ && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2f) {
        blankEnd = _endOfLineComment(source, i + 2);
      } else if (next == 0x2a) {
        blankEnd = _endOfBlockComment(source, i + 2);
      }
    }
    blankEnd ??= _stringLiteralEnd(source, i);
    if (blankEnd == null) {
      i++;
      continue;
    }
    for (var j = i; j < blankEnd; j++) {
      units[j] = 0x20 /* space */;
    }
    i = blankEnd;
  }
  return String.fromCharCodes(units);
}

/// Returns [code] unchanged when the union factory can resolve it, or
/// refuses generation with a diagnostic naming the field (#609). A leaf's
/// static-member default is stored verbatim by the resolver
/// (`hierarchy_resolver.dart` `defaultValueCode`) and would be emitted into
/// the union factory, which does not declare that member — the generated
/// library would not compile. A library-level constant the union factory
/// can see is allowed through unchanged.
String _defaultOrReject(
  String code,
  String selfLowered,
  String fieldName,
  Set<String> staticNames,
) {
  if (_referencesOwnStatic(code, selfLowered, staticNames)) {
    throw ArgumentError.value(
      code,
      'constructor default for $fieldName',
      'the default `$code` names a static member of the leaf, which the '
          'generated union does not re-declare, so the forwarded default would '
          'not resolve in the union factory\'s scope. Use a literal default or '
          'a reference the union factory can see.',
    );
  }
  return code;
}
