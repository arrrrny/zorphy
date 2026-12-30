/// Type-text helpers: dollar stripping and nested-generic rewriting.
///
/// Part of `helpers.dart`; see the facade for the shared emission utilities.
part of '../helpers.dart';

String replaceDollarTypesWithConcrete(String type) => _processDollarType(type);

/// Strips `$` from every identifier in [type], preserving all Record/Function
/// group syntax and nested generics.
///
/// A `<...>` is treated as a generic argument list only when it sits at
/// top-level bracket depth and closes at the end; a parenthesized Record or
/// Function group is a leaf, so its inner `<...>` is never sliced out
/// (issue #1440: `($Foo<int>, $Bar)` -> `(Foo<int>, Bar)`, not `(Foo<int>`).
String _processDollarType(String input) {
  final isNullable = input.endsWith('?');
  final base = isNullable ? input.substring(0, input.length - 1) : input;
  final processed = _processDollarTypeBase(base);
  return '$processed${isNullable ? '?' : ''}';
}

String _processDollarTypeBase(String input) {
  final genStart = _topLevelGenericStart(input);
  if (genStart == -1) return _stripDollarLeaf(input);
  final end = input.length - 1;
  final base = input.substring(0, genStart);
  final args = input.substring(genStart + 1, end);
  final cleanedBase = _stripDollarBase(base);
  final processedArgs = _splitDollarArgs(args)
      .map(_processDollarType)
      .join(',');
  return '$cleanedBase<$processedArgs>';
}

/// The index of the `<` starting [input]'s trailing generic, or `-1` when
/// [input] is not one: the `<` must sit at top-level bracket depth (not inside
/// a Record/Function group) and its matching `>` must be the final character.
int _topLevelGenericStart(String input) {
  var depth = 0;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (char == '(' || char == '{' || char == '[') {
      depth++;
      continue;
    }
    if (char == ')' || char == '}' || char == ']') {
      depth--;
      continue;
    }
    if (char == '<' && depth == 0) {
      var angleDepth = 1;
      var j = i + 1;
      while (j < input.length) {
        final argChar = input[j];
        if (argChar == '<') {
          angleDepth++;
        } else if (argChar == '>') {
          angleDepth--;
          if (angleDepth == 0) {
            return j == input.length - 1 ? i : -1;
          }
        }
        j++;
      }
      return -1;
    }
  }
  return -1;
}

/// Splits [args] on top-level commas, tracking every bracket kind so a Record
/// or Function group inside the arguments does not split its own commas.
List<String> _splitDollarArgs(String args) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < args.length; i++) {
    final char = args[i];
    if (char == '<' || char == '(' || char == '{' || char == '[') {
      depth++;
    } else if (char == '>' || char == ')' || char == '}' || char == ']') {
      depth--;
    } else if (char == ',' && depth == 0) {
      parts.add(args.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(args.substring(start));
  return parts;
}

/// Removes `$` from [base]'s identifiers, matching the original rule: a dotted
/// base keeps its prefix and strips `$` from the last segment only; a
/// non-dotted base strips every `$`.
String _stripDollarBase(String base) {
  if (base.contains('.')) {
    final lastDot = base.lastIndexOf('.');
    return base.substring(0, lastDot + 1) +
        base.substring(lastDot + 1).replaceAll('\$', '');
  }
  return base.replaceAll('\$', '');
}

String _stripDollarLeaf(String input) => _stripDollarBase(input);
