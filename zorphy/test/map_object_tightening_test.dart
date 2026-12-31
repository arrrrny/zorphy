import 'dart:io';

import 'package:test/test.dart';

/// Acceptance-criterion test for #1584.
///
/// The chore tightens loose `Map<String, dynamic>` / bare-`dynamic` signatures
/// to `Map<String, Object?>` / `Object?` in the CLI / json_to_entity /
/// checks_pubspec areas (and the two named public facades). This is a
/// behavior-preserving type tightening, so the acceptance criterion IS the
/// static type: there is no behavioral red→green (a stricter type can never
/// make a previously-passing behavior test fail-before/pass-after). So this
/// file asserts the criterion against the REAL sources — every tightened file
/// must contain zero loose `dynamic` type annotations outside comments/strings
/// — which is genuinely RED before the fix and GREEN after. The behavioral
/// negative controls are the existing paired suites for these areas (run green
/// on both sides).
///
/// Reads the real source files (never a stub/fake); fails on the unfixed tree,
/// which is what keeps the RED honest for a type-only change. Comments and
/// string literals are stripped first so the `'dynamic'` element of the
/// `_dartKeywords` set and the generated `'List<dynamic>'` type string in
/// engine.dart are not mistaken for type annotations.
///
/// Paths are repo-root relative; the repo root is located by walking up to the
/// directory holding both monorepo package pubspecs.

String _repoRoot() {
  var dir = Directory.current;
  while (dir.path != '/' &&
      !(File('${dir.path}/zorphy/pubspec.yaml').existsSync() &&
          File('${dir.path}/zorphy_annotation/pubspec.yaml').existsSync())) {
    dir = dir.parent;
  }
  if (dir.path == '/' ||
      !File('${dir.path}/zorphy/pubspec.yaml').existsSync()) {
    fail(
      'could not locate the zorphy monorepo root from ${Directory.current.path}',
    );
  }
  return dir.path;
}

/// Strips `//` line comments, `/* */` block comments, and string literals
/// (incl. raw `r'...'` and triple-quoted) so remaining `dynamic` tokens are
/// real type annotations.
String _stripCommentsAndStrings(String src) {
  final out = StringBuffer();
  var idx = 0;
  final n = src.length;
  while (idx < n) {
    final c = src[idx];
    if (c == '/' && idx + 1 < n && src[idx + 1] == '/') {
      while (idx < n && src[idx] != '\n') {
        idx++;
      }
      continue;
    }
    if (c == '/' && idx + 1 < n && src[idx + 1] == '*') {
      idx += 2;
      while (idx + 1 < n && !(src[idx] == '*' && src[idx + 1] == '/')) {
        idx++;
      }
      idx = (idx + 1 < n) ? idx + 2 : idx;
      continue;
    }
    // raw string prefix r"
    if (c == 'r' &&
        idx + 1 < n &&
        (src[idx + 1] == '\'' || src[idx + 1] == '"')) {
      idx++; // consume 'r'
    }
    if (idx < n && (src[idx] == '\'' || src[idx] == '"')) {
      final q = src[idx];
      if (idx + 2 < n && src[idx + 1] == q && src[idx + 2] == q) {
        idx += 3;
        while (idx < n) {
          if (src[idx] == '\\') {
            idx += 2;
            continue;
          }
          if (src[idx] == q &&
              idx + 2 < n &&
              src[idx + 1] == q &&
              src[idx + 2] == q) {
            idx += 3;
            break;
          }
          idx++;
        }
      } else {
        idx++;
        while (idx < n) {
          if (src[idx] == '\\') {
            idx += 2;
            continue;
          }
          if (src[idx] == q) {
            idx++;
            break;
          }
          idx++;
        }
      }
      out.write(' '); // replace the string literal with a space
      continue;
    }
    out.write(c);
    idx++;
  }
  return out.toString();
}

bool _hasLooseDynamic(String relPath) {
  final file = File('${_repoRoot()}/$relPath');
  final stripped = _stripCommentsAndStrings(file.readAsStringSync());
  return RegExp(r'\bdynamic\b').hasMatch(stripped);
}

/// The tightened files (repo-root relative). The two public facades
/// (`Sort.toJson`, `JsonToEntity.parse`) are tightened too — the issue names
/// them and api.txt regeneration is the supported mechanism.
const _tightenedFiles = <String>[
  'zorphy/lib/json_to_entity.dart',
  'zorphy/lib/src/json_to_entity/engine.dart',
  'zorphy/lib/src/json_to_entity/from_json_pipeline.dart',
  'zorphy/lib/src/cli/commands/update_commands.dart',
  'zorphy/lib/src/cli/services/import_resolver.dart',
  'zorphy/lib/src/cli/services/project_validator/checks_pubspec.dart',
  'zorphy_annotation/lib/src/query/sort.dart',
];

void main() {
  group('no loose dynamic type remains in the #1584 tightened files', () {
    for (final relPath in _tightenedFiles) {
      test('$relPath has zero loose dynamic type annotations', () {
        expect(
          _hasLooseDynamic(relPath),
          false,
          reason:
              '$relPath still carries a loose Map<String, dynamic>/dynamic '
              'type — the #1584 tightening was not applied here',
        );
      });
    }
  });
}
