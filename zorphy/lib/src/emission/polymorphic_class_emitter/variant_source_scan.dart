/// Character-level scanning for the variant rewriter: string literals,
/// comments and identifier boundaries.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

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
