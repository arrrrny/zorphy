// Guard for arrrrny/zorphy#1518: a raw-less `literalString(...)` in
// `zorphy/lib` emits live $-interpolation when its argument is not a plain
// `$`/`\`-free string literal, and the generated contract test then fails to
// compile. This test walks every `zorphy/lib/**/*.dart`, finds each
// `literalString(` call that carries no `raw:` named argument, and requires
// that the exact set of such call sites equals the pinned safe list below
// (file:line).
//
// A call with a `raw:` named argument (`raw: true` or a conditional such as
// `type_fit.dart:125`'s `raw: value.contains($) || ...`) is escaped by
// code_builder and is not raw-less. The 24 pinned sites are the ones with no
// `raw:` at all that are provably safe today: their generator-side results
// contain no literal `$` or `\` (fixed string constants, int salts, or values
// built from slugs/uuids/paths). The five unsafe sites the #1518 fix touched
// (`boundary_rows.dart:118` now uses `_string`, and
// `sample_value_ast_builder.dart:31/32/97/98` now pass `raw: true`) are
// deliberately NOT in the list — a raw-less call on a user-controlled name
// must fail here.
//
// A new raw-less call site — on a literal or not — is not in the pinned list
// and fails the suite, which is the point of the pin.

import 'dart:io';

import 'package:test/test.dart';

/// The 24 raw-less `literalString(` call sites that are provably safe, pinned
/// as `lib/<relative path>:<line>` (the zorphy package lib). Any other
/// raw-less call fails the guard.
const _pinnedRawLess = <String>{
  'lib/src/contract_test/contract_test_ast_emitter/descriptor_rows.dart:254',
  'lib/src/contract_test/contract_test_ast_emitter/union_group.dart:42',
  'lib/src/contract_test/contract_test_ast_emitter/union_group.dart:93',
  'lib/src/contract_test/contract_test_ast_emitter/union_group.dart:99',
  'lib/src/contract_test/contract_test_ast_emitter/variant_group.dart:122',
  'lib/src/contract_test/contract_test_ast_emitter/variant_group.dart:127',
  'lib/src/contract_test/sample_value_ast_builder.dart:75',
  'lib/src/contract_test/sample_value_ast_builder.dart:77',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:43',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:56',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:61',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:107',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:132',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:162',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:193',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:194',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:218',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:253',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:287',
  'lib/src/emission/boundary_codec_emitter/helper_specs.dart:322',
  'lib/src/emission/mock_fixture_emitter/type_fit.dart:134',
  'lib/src/emission/mock_fixture_emitter/type_fit.dart:135',
  'lib/src/emission/mock_fixture_emitter/type_fit.dart:137',
  'lib/src/emission/wire_codec_table_emitter.dart:192',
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

    final rawLess = <String>{};
    walk(libDir);
    files.forEach((path, content) {
      rawLess.addAll(_rawLessCalls(content, path));
    });

    expect(files, isNotEmpty, reason: 'no lib/**/*.dart found');

    final unexpected = rawLess.difference(_pinnedRawLess);
    final missing = _pinnedRawLess.difference(rawLess);

    expect(
      unexpected,
      isEmpty,
      reason: 'raw-less literalString( call(s) with no `raw:` argument outside '
          'the pinned 24 safe sites — these interpolate a live dollar sign and '
          'break the generated test:\n${unexpected.toList()..sort()}',
    );
    expect(
      missing,
      isEmpty,
      reason: 'pinned safe site(s) no longer present as raw-less — update the '
          'pin if a site was legitimately fixed:\n${missing.toList()..sort()}',
    );
  });
}

/// Returns `lib/...:line` for every `literalString(` call in [content] that
/// has no `raw:` named argument. Comments and string literal bodies are
/// masked first (length/newlines preserved) so text inside them is never
/// mistaken for code.
Set<String> _rawLessCalls(String content, String path) {
  final masked = _maskCommentsAndStrings(content);
  final hits = <String>{};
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
    if (!hasRaw) hits.add('$path:${_lineOf(content, idx)}');
    from = close + 1;
  }
  return hits;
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
    } else if (c == 0x72 && i + 2 < n &&
        chars[i + 1] == 0x27 &&
        chars[i + 2] == 0x27) {
      p = i + 2;
      isString = true;
    } else if (c == 0x72 && i + 2 < n &&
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
      if (d == 0x5C /* backslash */) {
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
    c == 0x5F || c == 0x24; // _ $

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
      throw StateError('zorphy package root not found from '
          '${Directory.current.path}');
    }
    seen.add(dir.path);
    dir = Directory('${dir.path}/..');
  }
}
