// The deprecation notices on the pre-v3 surface are a RELEASE PLAN made visible
// to consumers: each one names what replaces the symbol and the version that
// removes it. Nothing else in the repo asserts their text, so a silent edit —
// a typo'd version, a mangled replacement name — would ship to every consumer
// who reads a deprecation warning, and no test would notice.
//
// A Dart annotation's message is not reachable at runtime (`dart:mirrors` is
// not available in this package's test configuration), so the honest check is
// over the declaration's source: read the `@Deprecated(...)` block attached to
// the symbol and pin each string literal it carries, in source order. The
// analyzer folds those literals into one message, so pinning them one by one
// says WHICH half drifted — the replacement name or the removal version.
//
// Paired with lib/src/patch.dart (`Patch`) and lib/src/merge_mode.dart
// (`MergeMode`).

import 'dart:io';

import 'package:test/test.dart';

/// The string literals the `@Deprecated(...)` block attached to [anchor]
/// carries, unquoted, in source order.
///
/// [anchor] is the declaration text the annotation sits on. The block is read
/// from its opening parenthesis to the matching close, so a literal inside a
/// comment or a nested annotation cannot be mistaken for it.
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
  group('deprecation notices', () {
    test('Patch names its replacement and its removal version', () {
      expect(
        _deprecationLiterals(
          'lib/src/patch.dart',
          r'abstract class Patch<T> {',
        ),
        <String>[
          'Use ZorphyPatch<T>, the Zorphy v3 patch contract. ',
          'Will be removed in 3.9.0.',
        ],
        reason:
            'consumers read this message in every deprecation warning; the '
            'replacement name and the removal version are a release promise',
      );
    });

    test('MergeMode names its replacement and its removal version', () {
      expect(
        _deprecationLiterals('lib/src/merge_mode.dart', 'enum MergeMode {'),
        <String>[
          'Use the Zorphy v3 shared-part builder instead of merge modes. ',
          'Will be removed in 3.9.0.',
        ],
        reason:
            'the message points at the shared-part builder and promises '
            'removal in 3.9.0 — neither half may drift silently',
      );
    });
  });
}
