/// Rewriting variant factory calls in emitted source.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// Rewrites every `$Variant` identifier in [source] to `Variant` — the same
/// `$`-lowering every other generator applies, so a forwarded member body
/// that names `$NetworkFailure` or `$AppFailure` compiles against the
/// generated classes.
///
/// The rewrite is TOKEN-AWARE: only real identifier tokens lose their `$`.
/// `$` characters inside string literals (interpolation, raw strings,
/// escapes) and comments are copied verbatim. A raw `replaceAll(r'$', '')`
/// silently corrupted `'cost: $amount'` and `r'$raw'` (issue #281 review).
///
/// [variantShapes] holds the fields (in declaration order, with the source
/// field-formal defaults) of the union's variants whose SOURCE has no
/// `fromTrusted` (issue #293). A `$Variant(...)` CONSTRUCTOR invocation of
/// one of those is retargeted to the generated leaf's trusted constructor:
/// positional arguments are bound to the target field names, omitted fields
/// that had a source default are supplied, and type arguments are placed
/// before `.fromTrusted` (#291). A `$Variant.x` member access, a `$Variant`
/// type position, a switch OBJECT PATTERN, or a variant that declares
/// `fromTrusted` keeps the plain lowering — only the call shape is rewritten.
String _rewriteVariants(
  String source, {
  Map<String, List<PolymorphicField>> variantShapes = const {},
  Set<String>? archetypeNames,
}) {
  final result = <String>[];
  var i = 0;
  while (i < source.length) {
    final code = source.codeUnitAt(i);

    // Comments are prose: a `$` in them is never an identifier.
    if (code == 0x2f /* / */ && i + 1 < source.length) {
      final next = source.codeUnitAt(i + 1);
      if (next == 0x2f) {
        final end = _endOfLineComment(source, i + 2);
        result.add(source.substring(i, end));
        i = end;
        continue;
      }
      if (next == 0x2a) {
        final end = _endOfBlockComment(source, i + 2);
        result.add(source.substring(i, end));
        i = end;
        continue;
      }
    }

    // Skip the WHOLE string literal, interpolation and escapes included.
    final stringEnd = _stringLiteralEnd(source, i);
    if (stringEnd != null) {
      result.add(source.substring(i, stringEnd));
      i = stringEnd;
      continue;
    }

    if (code == 0x24 /* $ */ ) {
      var end = i + 1;
      while (end < source.length && _isIdentifierPart(source.codeUnitAt(end))) {
        end++;
      }
      if (end > i + 1) {
        final name = source.substring(i + 1, end);
        // When the caller knows the archetypes in scope, only a real
        // archetype reference is lowered: an unrelated local binding like
        // `final $value = 1` (and the string interpolation that names it)
        // must survive verbatim.
        if (archetypeNames != null && !archetypeNames.contains(name)) {
          result.add(source.substring(i, end));
          i = end;
          continue;
        }
        // `<...>` type arguments may sit between the name and the call's
        // `(`; whitespace may not. They are captured so a retargeted call
        // emits `Ready<T>.fromTrusted()` instead of `Ready.fromTrusted<T>()`.
        var cursor = end;
        var typeArgs = '';
        if (cursor < source.length && source.codeUnitAt(cursor) == 0x3c) {
          final typeArgsStart = cursor;
          var depth = 0;
          while (cursor < source.length) {
            final c = source.codeUnitAt(cursor);
            if (c == 0x3c) depth++;
            if (c == 0x3e && --depth == 0) {
              cursor++;
              break;
            }
            cursor++;
          }
          typeArgs = source.substring(typeArgsStart, cursor);
        }
        final isCall =
            cursor < source.length && source.codeUnitAt(cursor) == 0x28;
        final fields = variantShapes[name];
        if (isCall && fields != null) {
          final close = _matchingParen(source, cursor);
          if (close != null) {
            // [close] is one past the closing paren, so the argument text
            // excludes it.
            final args = source.substring(cursor + 1, close - 1);
            // An object pattern (`case $Variant(message: final message)`)
            // is a TYPE match, not a construction — retargeting it to
            // `Variant.fromTrusted(...)` produces unanalyzable code (#291).
            if (!_isObjectPattern(args)) {
              result.add(_retargetVariantCall(name, typeArgs, args, fields));
              i = close;
              continue;
            }
          }
        }
        result.add(name);
        i = end;
        continue;
      }
    }

    result.add(source[i]);
    i++;
  }
  return result.join();
}

/// Index just past the `)` matching the `(` at [open], or `null` when the
/// call is unterminated. Strings and comments are skipped so their parens
/// never change the nesting depth.
int? _matchingParen(String s, int open) {
  var depth = 0;
  var i = open;
  while (i < s.length) {
    final stringEnd = _stringLiteralEnd(s, i);
    if (stringEnd != null) {
      i = stringEnd;
      continue;
    }
    if (s.codeUnitAt(i) == 0x2f /* / */ && i + 1 < s.length) {
      final next = s.codeUnitAt(i + 1);
      if (next == 0x2f) {
        i = _endOfLineComment(s, i + 2);
        continue;
      }
      if (next == 0x2a) {
        i = _endOfBlockComment(s, i + 2);
        continue;
      }
    }
    final c = s.codeUnitAt(i);
    if (c == 0x28 /* ( */ ) depth++;
    if (c == 0x29 /* ) */ && --depth == 0) return i + 1;
    i++;
  }
  return null;
}

/// Whether an argument list is an object PATTERN rather than a constructor
/// invocation. Object patterns bind with `final`/`var` (or `_`) inside their
/// fields; a real expression argument never contains those tokens. Keeping
/// the check to this narrow, positive signal avoids rewriting ordinary calls
/// while leaving the plain `$Variant` -> `Variant` type lowering intact.
bool _isObjectPattern(String args) =>
    RegExp(r'(^|[,{(\s])(final|var)\s').hasMatch(args);
