// Guard for arrrrny/zorphy#1518: a raw-less `literalString(...)` in
// `zorphy/lib` emits live $-interpolation when its argument is not a plain
// `$`/`\`-free string literal, and the generated contract test then fails to
// compile. This test walks every `zorphy/lib/**/*.dart`, finds each
// `literalString(` call that carries no `raw:` named argument, and requires
// that the exact set of such call sites equals the pinned safe list below
// (file + a fingerprint of the pinned line's trimmed source text, so a line
// shift elsewhere in the file does not rot the pin).
//
// A call with a `raw:` named argument (`raw: true` or a conditional such as
// `type_fit.dart:125`'s `raw: value.contains($) || ...`) is escaped by
// code_builder and is not raw-less. The 24 pinned sites are the ones with no
// `raw:` at all that are provably safe today: their generator-side results
// contain no literal `$` or `\` (fixed string constants, int salts, or values
// built from slugs/uuids/paths). The five unsafe sites the #1518 fix touched
// are deliberately NOT in the list: `boundary_rows.dart:118` now routes the
// null-row key through `_string`, and `sample_value_ast_builder.dart`'s
// string/object sample pairs (`_stringSamplePair`) now pass a conditional
// `raw: needsRaw(...)` instead of a raw-less `literalString` — a raw-less call
// on a user-controlled name must fail here.
//
// A new raw-less call site — on a literal or not — is not in the pinned list
// and fails the suite, which is the point of the pin.

import 'dart:io';

import 'package:test/test.dart';

/// A pinned raw-less call site: its path plus an 8-hex FNV-1a fingerprint of
/// the pinned line's trimmed source text. The fingerprint — not the line
/// number — is the identity, so adding or removing lines above a site (or
/// elsewhere in the file) does not rot the pin; only a change to the pinned
/// call's own line flips the fingerprint, which forces a deliberate re-pin
/// after the call is re-verified safe.
typedef _SiteKey = ({String path, String fp});

/// The 24 raw-less `literalString(` call sites that are provably safe, pinned
/// as `lib/<relative path>` + a fingerprint of the call line's trimmed source
/// text. Any other raw-less call fails the guard.
const _pinnedRawLess = <_SiteKey>{
  (
    path:
        'lib/src/contract_test/contract_test_ast_emitter/descriptor_rows.dart',
    fp: '088a0eb1',
  ),
  (
    path: 'lib/src/contract_test/contract_test_ast_emitter/union_group.dart',
    fp: '1324fbbd',
  ),
  (
    path: 'lib/src/contract_test/contract_test_ast_emitter/union_group.dart',
    fp: 'b229eb00',
  ),
  (
    path: 'lib/src/contract_test/contract_test_ast_emitter/union_group.dart',
    fp: 'a63a45fc',
  ),
  (
    path: 'lib/src/contract_test/contract_test_ast_emitter/variant_group.dart',
    fp: 'fee33e19',
  ),
  (
    path: 'lib/src/contract_test/contract_test_ast_emitter/variant_group.dart',
    fp: '1d8b2d6e',
  ),
  (path: 'lib/src/contract_test/sample_value_ast_builder.dart', fp: '5ba79a0f'),
  (path: 'lib/src/contract_test/sample_value_ast_builder.dart', fp: '0c63d815'),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '8f3f402f',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '0ce48bd9',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: 'a148107b',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '9f3c9e10',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '041eb941',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '80e63888',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '960bf5f3',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '736f9c9e',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '0d7b12a7',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '5e106972',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '802f6eac',
  ),
  (
    path: 'lib/src/emission/boundary_codec_emitter/helper_specs.dart',
    fp: '9559c0be',
  ),
  (path: 'lib/src/emission/mock_fixture_emitter/type_fit.dart', fp: '81274d7b'),
  (path: 'lib/src/emission/mock_fixture_emitter/type_fit.dart', fp: '29e59d50'),
  (path: 'lib/src/emission/mock_fixture_emitter/type_fit.dart', fp: 'a808d3da'),
  (path: 'lib/src/emission/wire_codec_table_emitter.dart', fp: '0d5f2d78'),
};

void main() {
  test('no raw-less literalString outside the pinned 24 safe sites (zorphy#1518)', () {
    final root = _zorphyRoot();
    final libDir = Directory('${root.path}/lib');
    expect(libDir.existsSync(), isTrue, reason: 'no lib/ under ${root.path}');

    final files = <String, String>{};
    void walk(Directory dir) {
      for (final entity in dir.listSync()) {
        if (entity is Directory) {
          walk(entity);
        } else if (entity is File && entity.path.endsWith('.dart')) {
          final rel = entity.path.substring('${root.path}/lib/'.length);
          files['lib/$rel'] = entity.readAsStringSync();
        }
      }
    }

    final rawLess = <_SiteKey, int>{};
    walk(libDir);
    files.forEach((path, content) {
      rawLess.addAll(_rawLessCalls(content, path));
    });

    expect(files, isNotEmpty, reason: 'no lib/**/*.dart found');

    final unexpected = rawLess.keys.toSet().difference(_pinnedRawLess);
    final missing = _pinnedRawLess.difference(rawLess.keys.toSet());

    expect(
      unexpected,
      isEmpty,
      reason:
          'raw-less literalString( call(s) with no `raw:` argument outside '
          'the pinned 24 safe sites — these interpolate a live dollar sign and '
          'break the generated test:\n${_describeHits(rawLess, unexpected)}',
    );
    expect(
      missing,
      isEmpty,
      reason:
          'pinned safe site(s) no longer present as raw-less — update the '
          'pin if a site was legitimately fixed:\n${_describePins(missing)}',
    );
  });
}

/// Returns the fingerprint-keyed, line-numbered hit for every
/// `literalString(` call in [content] that has no `raw:` named argument.
/// Comments and string literal bodies are masked first (length/newlines
/// preserved) so text inside them is never mistaken for code. The key is the
/// file plus a fingerprint of the call line's trimmed source text; the line
/// number is display data, not identity, so a line shift elsewhere in the file
/// does not rot the pin.
Map<_SiteKey, int> _rawLessCalls(String content, String path) {
  final masked = _maskCommentsAndStrings(content);
  final hits = <_SiteKey, int>{};
  const name = 'literalString';
  var from = 0;
  while (true) {
    final idx = masked.indexOf(name, from);
    if (idx < 0) break;
    final after = idx + name.length;
    if (after < masked.length && _isIdentChar(masked.codeUnitAt(after))) {
      from = after;
      continue;
    }
    final open = _skipWhitespace(masked, after, 0x28); // '('
    if (open < 0) {
      from = after;
      continue;
    }
    final close = _matchParen(masked, open);
    if (close < 0) {
      from = after;
      continue;
    }
    final argText = masked.substring(open + 1, close);
    final hasRaw = RegExp(r'\braw\s*:').hasMatch(argText);
    if (!hasRaw) {
      final line = _lineOf(content, idx);
      hits[(path: path, fp: _lineFingerprint(_lineText(content, line)))] = line;
    }
    from = close + 1;
  }
  return hits;
}

/// The trimmed text of 1-based [line] in [content].
String _lineText(String content, int line) {
  return content.split('\n')[line - 1].trim();
}

/// FNV-1a 32 of [text], rendered as 8 lowercase hex chars — a stable, short
/// identity for the pinned line's source text.
String _lineFingerprint(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

/// `path:line` per unexpected hit, for the failure message.
String _describeHits(Map<_SiteKey, int> hits, Set<_SiteKey> keys) {
  final lines = keys.map((k) => '${k.path}:${hits[k]}').toList()..sort();
  return lines.join('\n');
}

/// `path (fp …)` per missing pin, for the failure message.
String _describePins(Set<_SiteKey> keys) {
  final lines = keys.map((k) => '${k.path} (fp ${k.fp})').toList()..sort();
  return lines.join('\n');
}

/// Blanks `//`, `/* */` and string/char literal bodies (and their quotes) with
/// spaces, preserving length and newlines so offsets/lines stay valid.
String _maskCommentsAndStrings(String src) {
  final chars = src.codeUnits;
  final buf = StringBuffer();
  int i = 0;
  final n = chars.length;
  void blank(int from, int to) {
    for (int k = from; k < to; k++) {
      buf.writeCharCode(chars[k] == 0x0A ? 0x0A : 0x20);
    }
  }

  while (i < n) {
    final c = chars[i];
    if (c == 0x2F && i + 1 < n && chars[i + 1] == 0x2F) {
      var j = i;
      while (j < n && chars[j] != 0x0A) {
        j++;
      }
      blank(i, j);
      i = j;
      continue;
    }
    if (c == 0x2F && i + 1 < n && chars[i + 1] == 0x2A) {
      var j = i + 2;
      while (j + 1 < n && !(chars[j] == 0x2A && chars[j + 1] == 0x2F)) {
        j++;
      }
      j = (j + 1 < n) ? j + 1 : n;
      blank(i, j);
      i = j;
      continue;
    }
    // String literal (optionally raw: a leading r before the quote), or a
    // plain character.
    final int start = i;
    int p = i;
    bool isString = false;
    if (c == 0x27 || c == 0x22) {
      p = i;
      isString = true;
    } else if (c == 0x72 /* r */ &&
        i + 1 < n &&
        (chars[i + 1] == 0x27 || chars[i + 1] == 0x22)) {
      p = i + 1;
      isString = true;
    } else if (c == 0x72 &&
        i + 2 < n &&
        chars[i + 1] == 0x27 &&
        chars[i + 2] == 0x27) {
      p = i + 2;
      isString = true;
    } else if (c == 0x72 &&
        i + 2 < n &&
        chars[i + 1] == 0x22 &&
        chars[i + 2] == 0x22) {
      p = i + 2;
      isString = true;
    }
    if (!isString) {
      buf.writeCharCode(c);
      i++;
      continue;
    }
    final q = chars[p];
    final triple = p + 2 < n && chars[p + 1] == q && chars[p + 2] == q;
    var k = p + (triple ? 3 : 1);
    while (k < n) {
      final d = chars[k];
      if (d == 0x5C /* backslash */ ) {
        k += 2;
        continue;
      }
      if (triple) {
        if (d == q && k + 2 < n && chars[k + 1] == q && chars[k + 2] == q) {
          k += 3;
          break;
        }
        k++;
      } else {
        if (d == q) {
          k++;
          break;
        }
        k++;
      }
    }
    blank(start, k);
    i = k;
  }
  return buf.toString();
}

bool _isIdentChar(int c) =>
    (c >= 0x61 && c <= 0x7A) || // a-z
    (c >= 0x41 && c <= 0x5A) || // A-Z
    (c >= 0x30 && c <= 0x39) || // 0-9
    c == 0x5F ||
    c == 0x24; // _ $

/// Index of [open] after skipping whitespace, or -1.
int _skipWhitespace(String s, int from, int open) {
  var i = from;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == open) return i;
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
      i++;
      continue;
    }
    return -1;
  }
  return -1;
}

int _matchParen(String s, int open) {
  var depth = 0;
  for (var i = open; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c == 0x28) {
      depth++;
    } else if (c == 0x29) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return -1;
}

int _lineOf(String content, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < content.length; i++) {
    if (content.codeUnitAt(i) == 0x0A) line++;
  }
  return line;
}

/// The zorphy package root: the nearest directory (or `<dir>/zorphy`) holding
/// a `pubspec.yaml` named `zorphy`, searching up from the cwd.
Directory _zorphyRoot() {
  var dir = Directory.current.absolute;
  final seen = <String>{};
  while (true) {
    for (final base in <Directory>[dir, Directory('${dir.path}/zorphy')]) {
      final pubspec = File('${base.path}/pubspec.yaml');
      if (pubspec.existsSync() &&
          pubspec.readAsStringSync().contains('name: zorphy')) {
        return base;
      }
    }
    if (dir.path == '/' || dir.path == '.' || seen.contains(dir.path)) {
      throw StateError(
        'zorphy package root not found from '
        '${Directory.current.path}',
      );
    }
    seen.add(dir.path);
    dir = Directory('${dir.path}/..');
  }
}
