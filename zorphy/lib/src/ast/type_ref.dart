/// Escape-free type-reference helpers for code_builder Specs.
///
/// These functions produce [TypeReference] objects suitable for use in
/// [Spec] instances, without relying on string escaping.
library;

import 'package:code_builder/code_builder.dart';

import '../utils/string_utils.dart';

/// References an arbitrary Dart type by its fully-qualified or simple name.
///
/// Works around a code_builder 4.x bug where [TypeReference.isNullable]
/// is silently ignored when emitting [Field] types, [Parameter] types,
/// and method return types — the `?` suffix is always dropped.
///
/// The workaround: for any nullable type, the full type string
/// (including `?`) is stored in [TypeReference.symbol] with an empty
/// `types` list, so code_builder emits it verbatim.
TypeReference referType(String type) {
  final isNullable = type.endsWith('?');
  final cleanType = isNullable ? type.substring(0, type.length - 1) : type;
  if (isNullable) {
    // Workaround: code_builder 4.x ignores isNullable when types is non-empty.
    // Store the full type string (with ?) in symbol and leave types empty so
    // code_builder emits it verbatim.
    return TypeReference((t) {
      t.symbol = type;
    });
  }
  final ltIndex = _trailingGenericStart(cleanType);
  if (ltIndex != -1) {
    final rtIndex = cleanType.length - 1;
    final baseName = cleanType.substring(0, ltIndex);
    final typeArgsStr = cleanType.substring(ltIndex + 1, rtIndex);

    final typeArgs = _splitTypeArgs(typeArgsStr).map(referType).toList();
    return TypeReference((t) {
      t.symbol = baseName;
      t.types.addAll(typeArgs);
    });
  }

  // A leaf: a simple name, a Dart 3 Record group, or a Function type. A
  // parenthesized group is not a trailing generic, so it is stored verbatim
  // — decomposing it would truncate the record/function into invalid Dart
  // (issue #1440: `(List<int>, String)` -> `(List<int>`).
  return TypeReference((t) {
    t.symbol = cleanType;
  });
}

TypeReference referZorphyClass(String name) => referType(name);

TypeReference referZorphySealedBase(String name) => referType('\$$name');

TypeReference referSibling(String name) => referType(name);

TypeReference withLibrary(TypeReference ref, String library) {
  return TypeReference((t) {
    t.symbol = ref.symbol;
    t.isNullable = ref.isNullable;
    t.types.addAll(ref.types);
    t.url = library;
  });
}

TypeReference referConcreteType(String type) =>
    referType(type.replaceAll('\$', ''));

List<String> _splitTypeArgs(String args) {
  if (args.isEmpty) return [];
  return splitTopLevel(args).map((part) => part.trim()).toList();
}

/// The index of the `<` that starts [cleanType]'s trailing generic argument
/// list, or `-1` when the string is not a trailing generic.
///
/// A generic qualifies only when its `<` sits at top-level bracket depth — no
/// unclosed `(`, `{` or `[` precedes it, so a Record/Function group's `<`
/// (which lives inside such a group) is not mistaken for the generic — and its
/// matching `>` is the string's final character. Anything else (a Record, a
/// Function type, or malformed text) is a leaf and must not be decomposed.
/// Without this guard, `referType('(List<int>, String)')` decomposed the
/// `<...>` inside the record and emitted `(List<int>` (issue #1440).
int _trailingGenericStart(String cleanType) {
  var depth = 0;
  for (var i = 0; i < cleanType.length; i++) {
    final char = cleanType[i];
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
      while (j < cleanType.length) {
        final argChar = cleanType[j];
        if (argChar == '<') {
          angleDepth++;
        } else if (argChar == '>') {
          angleDepth--;
          if (angleDepth == 0) break;
        }
        j++;
      }
      return angleDepth == 0 && j == cleanType.length - 1 ? i : -1;
    }
  }
  return -1;
}
