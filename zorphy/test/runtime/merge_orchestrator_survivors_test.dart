// Pins the surviving mutants of lib/src/merge/merge_orchestrator.dart (the
// ten-survivor fix for the 100% mutation gate).
//
// L19 `'Use the Zorphy v3 shared-part builder instead of region merging. '`
//     -> `'shared+part'`, and
// L20 `'Will be removed in 3.9.0.'` -> `'-3.9.0.'`.
//
// The message is the release plan the merge surface advertises to every
// consumer that still calls it: it names the replacement (the v3 shared-part
// builder) and the version that removes the class. A Dart annotation message is
// not reachable at runtime, so the honest check is over the declaration's
// source — read the `@Deprecated(...)` block above `class MergeOrchestrator` and
// pin each string literal the analyzer folds into the message. Both halves are
// asserted separately so a drift says WHICH half moved.
//
// It lives in `test/runtime/` because that is the suite the mutation scope's
// test ladder runs for this file: an assertion the sweep never executes grades
// nothing, however true it is.

import 'dart:io';

import 'package:test/test.dart';

/// The string literals the `@Deprecated(...)` block attached to [anchor]
/// carries, unquoted, in source order.
List<String> _deprecationLiterals(String path, String anchor) {
  final source = File(path).readAsStringSync();
  final declaration = source.indexOf(anchor);
  if (declaration < 0) {
    throw StateError('no `$anchor` in $path');
  }
  final annotation = source.lastIndexOf('@Deprecated(', declaration);
  if (annotation < 0) {
    throw StateError('no `@Deprecated(` above `$anchor` in $path');
  }
  final open = source.indexOf('(', annotation);
  final close = _matchingParen(source, open);
  final block = source.substring(open + 1, close);

  final literal = RegExp(r"'([^'\\]|\\.)*'");
  final parts = <String>[
    for (final match in literal.allMatches(block))
      match[0]!.substring(1, match[0]!.length - 1),
  ];
  if (parts.isEmpty) {
    throw StateError(
      'the `@Deprecated(` block above `$anchor` carries no message',
    );
  }
  return parts;
}

/// The index of the `)` closing the `(` at [open].
int _matchingParen(String source, int open) {
  var depth = 0;
  for (var index = open; index < source.length; index++) {
    final char = source[index];
    if (char == '(') depth++;
    if (char == ')') {
      depth--;
      if (depth == 0) return index;
    }
  }
  throw StateError('unbalanced parentheses at offset $open');
}

void main() {
  group('MergeOrchestrator deprecation notice (L19, L20)', () {
    test('names the shared-part builder as the replacement', () {
      expect(
        _deprecationLiterals(
          'lib/src/merge/merge_orchestrator.dart',
          'class MergeOrchestrator {',
        ),
        <String>[
          'Use the Zorphy v3 shared-part builder instead of region merging. ',
          'Will be removed in 3.9.0.',
        ],
        reason:
            'the first half points a consumer at `shared-part`, the one '
            'mechanism that replaces region merging',
      );
    });

    test('promises removal in 3.9.0', () {
      final literals = _deprecationLiterals(
        'lib/src/merge/merge_orchestrator.dart',
        'class MergeOrchestrator {',
      );
      expect(
        literals.last,
        'Will be removed in 3.9.0.',
        reason:
            'the removal version is the release plan: a mangled number reads '
            'as a version that does not exist',
      );
    });
  });
}
