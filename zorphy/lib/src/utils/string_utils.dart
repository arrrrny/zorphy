/// String helpers shared by the parser, the AST helpers, the CLI and the
/// emitters: top-level comma splitting and Dart string-literal escaping.
///
/// They live here, under `src/utils/`, so no layer has to depend on another
/// merely to reuse them (issue #1116): the parser used to import the CLI's
/// `naming_utils.dart`, and two emitters each carried their own escaping.
library;

/// Splits [input] on commas that sit at bracket depth zero.
///
/// A comma nested inside `<...>`, `(...)` or `[...]` is part of the surrounding
/// argument, so `A, B<C, D>` yields `['A', ' B<C, D>']`. Segments are returned
/// verbatim (untrimmed, empty segments kept); a caller that wants argument-like
/// parts trims and filters them itself.
List<String> splitTopLevel(String input) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (char == '<' || char == '(' || char == '[') depth++;
    if (char == '>' || char == ')' || char == ']') depth--;
    if (char == ',' && depth == 0) {
      parts.add(input.substring(start, i));
      start = i + 1;
    }
  }
  if (start < input.length) parts.add(input.substring(start));
  return parts;
}

/// [value] as a single-quoted Dart string literal.
///
/// Backslash, single quote and `$` are escaped: a field name is a legal Dart
/// identifier and may contain `$` (a `$price` or `$$all` field, zorphy#534),
/// which would otherwise open an interpolation in the emitted source.
String dartStringLiteral(String value) => "'${dartStringContents(value)}'";

/// [value] escaped for the inside of a single-quoted Dart string literal, with
/// no surrounding quotes.
///
/// For a caller that composes a larger literal itself (`toString`'s
/// `'<name>: $<getter>'` label, whose value slot is a real interpolation).
String dartStringContents(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll("'", "\\'")
    .replaceAll(r'$', r'\$');
