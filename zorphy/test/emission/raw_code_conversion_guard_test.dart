// Migration guard for arrrrny/zorphy#1692 — the follow-up increment for PR
// #1659: convert the convertible raw `Code(...)` emission residuals to typed
// code_builder AST nodes (parent #1580 criterion 1).
//
// Each test asserts the REMAINING raw `Code(` count in one named residual file
// equals its irreducible set: sites the pinned code_builder 4.13.0 cannot build
// with byte-identical output, or whose conversion requires an out-of-scope edit
// to an unnamed helper. The counts are driven to their targets as the
// increment lands (see specs/1692-typed-codebuilder-emission/tdd/cycle-log.md);
// a rising count means a raw template came back, and a count ABOVE the target
// means convertible work was skipped.
//
// Irreducible sets (reason in the per-file test comment):
//  - runtime-interpolated generated strings: code_builder 4.13.0 has no
//    interpolated-string expression node, and rebuilding them with `+` drifts
//    the emitted text the goldens pin;
//  - values produced by String-returning helpers in files the issue does not
//    name (`encode.dart` `_wireExpression`, `key_helpers.dart`):
//    typing the assignment needs those helpers to return typed expressions,
//    which is outside the brief's blast radius;
//  - `Parameter.defaultTo` is `Code?` by the 4.13 API;
//  - multi-line blocks with hand-written indentation: the emitter's block
//    formatting does not reproduce the templates' exact bytes.
import 'dart:io';

import 'package:test/test.dart';

/// The zorphy package root, walked up from [Directory.current].
Directory _packageRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        Directory('${dir.path}/lib/src/emission').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('could not locate the zorphy package root above ${dir.path}');
    }
    dir = parent;
  }
}

/// Raw `Code(` occurrences in [relPath] with comments stripped (same counting
/// rule as `test/emission/raw_code_ratchet_test.dart`; `CodeExpression(` does
/// not contain the `Code(` substring).
int _countRawCode(String relPath) {
  final src = File('${_packageRoot().path}/lib/src/emission/$relPath')
      .readAsStringSync()
      .replaceAll(RegExp(r'/\*.*?\*/'), '')
      .replaceAll(RegExp(r'//[^\n]*'), '');
  var count = 0;
  var from = 0;
  while (true) {
    final idx = src.indexOf('Code(', from);
    if (idx < 0) break;
    count++;
    from = idx + 4;
  }
  return count;
}

void main() {
  group('raw Code( conversion guard (#1692 increment)', () {
    test('towire_body.dart leaves only its irreducible templates (4)', () {
      // Remaining: 29 (runtime `$depth`/`$maxDepth` interpolation in the
      // max_depth_exceeded reason string — no InterpolatedString node, `+`
      // drifts the golden), 115/122/138 (the map writes whose `$value` comes
      // from `_wireExpression`, a String-returning helper in encode.dart — an
      // unnamed file, outside this brief's blast radius; typing the assignment
      // needs that helper to return a typed Expression). Converted this
      // increment: line 70 `map['schemaVersion'] = <n>;` (baked int).
      expect(
        _countRawCode('boundary_codec_emitter/towire_body.dart'),
        4,
        reason:
            'towire_body.dart raw Code( count is '
            '${_countRawCode('boundary_codec_emitter/towire_body.dart')}, '
            'expected 4 irreducible (see the file header).',
      );
    });

    test('fromwire_body.dart leaves only its irreducible/deferred templates (24)', () {
      // Remaining 24 after this increment converts line 208 (`var rawMap =
      // raw;` else-arm) and line 275 (the ignored-field `violations.add`) to
      // typed code_builder. Line 190 is the multi-line schemaVersion envelope
      // template and stays (formatting). The rest:
      //  - runtime-interpolated generated strings (148 `'$runtimeType'`,
      //    214 `'depth <= $maxDepth'`/`'depth $depth'`): no InterpolatedString
      //    node, and `+` drifts the golden text — irreducible;
      //  - multi-line blocks with hand-written indentation (33-76 dispatch,
      //    135 brace-less if, 190 envelope, 226 intent guard, 253-269 strict
      //    mode, 303 inline if-block): the emitter's block/brace formatting
      //    does not reproduce the templates' exact bytes — irreducible-for-
      //    byte-identical;
      //  - line 32 (tag declaration): the typed `declareFinal`+type double-
      //    spaces and `index()` multilines the brackets in this position
      //    (measured golden diff: `final  Object?  tag = raw  [\n'kind'\n];`),
      //    so it does not convert byte-identically this slice — deferred;
      //  - lines 78/347 (`return BoundaryErr<T>`/`BoundaryOk<T>(...)`):
      //    single statements but their type argument is a possibly-generic
      //    resultType, which the 4.13 invoke typeArguments (List<Reference>)
      //    cannot express in one construction — deferred.
      expect(
        _countRawCode('boundary_codec_emitter/fromwire_body.dart'),
        24,
        reason:
            'fromwire_body.dart raw Code( count is '
            '${_countRawCode('boundary_codec_emitter/fromwire_body.dart')}, '
            'expected 24 after converting 208/275 (see the test header).',
      );
    });

    test('sections_a.dart leaves only its irreducible/deferred templates (7)', () {
      // Remaining 7: the original 5 (85 principalKeyFields, 143 validateKey,
      // 194 _keySegment, 218/257 keyDigestOf/keyComponent) PLUS the two
      // $-escape templates added for zorphy#534 — the encodeKey map and the
      // keyDigest map. Both build their string keys with `dartStringLiteral`
      // inside a `Code(...)` template because code_builder 4.13.0's
      // `literalString` leaves a `$`-bearing key raw (`'$price'`), and the
      // pinned version exposes no typed string-literal escaper — the same
      // deferred idiom as keyDigestOf/keyComponent, which this list already
      // accepts. Raising this ratchet is the accepted cost of the #534 fix;
      // converting these two to typed nodes needs the same clean typed rebuild
      // the keyDigestOf/keyComponent sites are deferred to.
      // Remaining 7 after this increment converts line 100 (`return
      // principalKeyFields.single;`):
      //  - 85 principalKeyFields: the elements are the `fieldDescriptor`
      //    String-seam's rendered text (a String Function, sections_a.dart:17)
      //    — a String-returning seam cannot be lifted into Expression nodes
      //    without changing its contract (documented in-code) — irreducible;
      //  - 143 validateKey: the body is `_validateKeyBody(...)` (key_helpers.dart),
      //    a String-returning helper in an unnamed file — converting needs that
      //    helper to return a typed body (out-of-scope edit) — blocked;
      //  - 194 _keySegment: the body is the const `_keySegmentBody`
      //    (key_helpers.dart) whose return string interpolates `$field`/`$tag`/
      //    `$text` at runtime — no InterpolatedString node — irreducible;
      //  - 218/257 keyDigestOf/keyComponent: single-code-site bodies that build
      //    a throw-if/switch or a `+`-chain; deferred this slice pending a
      //    clean typed rebuild verified against the descriptor goldens
      //    (emitter block/switch formatting risk).
      //  - the #534 encodeKey map and keyDigest map (added in fec4066b):
      //    `dartStringLiteral` inside a `Code(...)` template — code_builder
      //    4.13.0 `literalString` leaves `$` keys raw and exposes no typed
      //    escaper; same deferred idiom as keyDigestOf/keyComponent above.
      expect(
        _countRawCode('entity_descriptor_generator/sections_a.dart'),
        7,
        reason:
            'sections_a.dart raw Code( count is '
            '${_countRawCode('entity_descriptor_generator/sections_a.dart')}, '
            'expected 7 (5 irreducible + the two #534 dollar-escape templates) '
            'after converting 100 (see the test header).',
      );
    });
  });
}
