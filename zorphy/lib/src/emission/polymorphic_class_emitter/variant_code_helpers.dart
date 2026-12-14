/// Code-shape helpers the variant scanner and the default-rejection path
/// share.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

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
