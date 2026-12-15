// Release scan for arrrrny/zorphy#844: the intent IDENTITY path must never ask
// the runtime for a machine-readable type name.
//
// Before #844 the durable intent name was `intent.runtimeType.toString()` in
// the WAL journal, and the intent's own `intentName` was the polymorphic
// discriminator — both artefacts of the class name rather than declared wire
// contracts. `runtimeType.toString()` is not AOT-stable across obfuscation /
// minification, so a replay recorded by one build could not be resolved by the
// next.
//
// The generated `descriptor.intentName` is the declared replacement, and every
// identity-bearing source in this repo must stay free of the reflective form.
// This is a SOURCE scan on purpose: the property is "no such expression exists
// on the identity path", which a runtime assertion cannot prove.

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:test/test.dart';

/// Every source that computes or emits an intent's identity name.
///
/// - `intent_emitter.dart` emits `intentName` / `intentDigest()` / the
///   descriptor, so an expression here reaches every generated intent.
/// - `intent.dart` folds the name into the canonical digest.
/// - `hierarchy_resolver.dart` resolves the declared name into the IR.
const List<String> identitySources = <String>[
  'lib/src/emission/intent_emitter.dart',
  '../zorphy_annotation/lib/src/intent.dart',
  'lib/src/parser/hierarchy_resolver.dart',
];

/// The intent emitter's whole library: the facade plus every part it owns.
///
/// The emitter is decomposed (issue #1116), so an identity expression may live
/// in any of its modules; scanning only the facade would let one slip.
String _intentEmitterSource() {
  final partDir = Directory('lib/src/emission/intent_emitter');
  final files = <File>[
    File('lib/src/emission/intent_emitter.dart'),
    if (partDir.existsSync())
      ...partDir.listSync().whereType<File>().where(
        (f) => f.path.endsWith('.dart'),
      ),
  ];
  return files.map((f) => f.readAsStringSync()).join('\n');
}

/// [path]'s source, expanded for a decomposed library.
String _sourceOf(String path) => path == 'lib/src/emission/intent_emitter.dart'
    ? _intentEmitterSource()
    : File(path).readAsStringSync();

/// [source] with every comment removed, so a doc comment that NAMES the
/// reflective form (explaining what the declared name replaces) is not read as
/// code that uses it. Only executable source is scanned.
///
/// The analyzer's own scanner decides what a comment is, so a `//` inside a
/// string literal stays code (a line such as `'https://…'` is no longer
/// truncated at the scheme) and `/* … */` blocks are stripped too. Line breaks
/// are preserved so a failure still points at the original line.
String _code(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final comments = <CommentToken>[];
  for (Token? token = unit.beginToken; token != null; token = token.next) {
    for (
      Token? comment = token.precedingComments;
      comment is CommentToken;
      comment = comment.next
    ) {
      comments.add(comment);
    }
    if (token.type == TokenType.EOF) break;
  }
  final out = StringBuffer();
  var offset = 0;
  for (final comment in comments) {
    out.write(source.substring(offset, comment.offset));
    // Keep every line break the comment spanned, so line numbers stay true.
    out.write('\n' * '\n'.allMatches(comment.lexeme).length);
    offset = comment.end;
  }
  out.write(source.substring(offset));
  return out.toString();
}

void main() {
  group('#844 — the intent identity path is runtimeType-free', () {
    test('no identity source calls runtimeType.toString()', () {
      for (final path in identitySources) {
        final source = _code(_sourceOf(path));
        expect(
          source,
          isNot(contains('runtimeType.toString()')),
          reason:
              '$path must read the declared name (IR/descriptor) instead of '
              'asking the runtime for the type name',
        );
      }
    });

    test('the emitter writes intentName as a literal', () {
      // A literal is what makes the name AOT-stable: the getter body must be a
      // `literalString`, never an expression over the instance.
      final source = _intentEmitterSource();
      final getter = RegExp(
        r'Method _intentNameGetter\(ZorphyNodeIr node\) \{[\s\S]*?\n  \}',
      ).firstMatch(source);
      expect(getter, isNotNull, reason: 'the intentName getter must exist');
      expect(
        getter!.group(0),
        contains('literalString(_intentName(node), raw: true)'),
        reason: 'the emitted intentName must be a content-preserving literal',
      );
      // And the declared name comes from the IR, defaulting to the class name.
      expect(
        source,
        contains('node.intentName ?? node.cleanName'),
        reason: 'the IR name wins; the class name is the default',
      );
    });
  });
}
