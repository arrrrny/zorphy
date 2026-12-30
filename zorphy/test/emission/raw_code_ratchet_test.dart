// Ratchet gate for arrrrny/zorphy#1580 ([CQ04] migrate raw Code(...) string
// templates in emission/** to typed code_builder AST).
//
// Guards:
//   1. RED DRIVER — emit_stage.dart must have ZERO raw `Code(` that are NOT a
//      defaultTo value. Its defaultTo values are inherently `Code?` by the
//      code_builder 4.13 `Parameter.defaultTo` API (a named capability gap, not
//      a template this migration can type); every OTHER template (the return
//      bodies) must be a typed code_builder node. Red until migrated.
//   2. GLOBAL RATchet — the total raw `Code(` count in lib/src/emission/** must
//      never exceed the committed BASELINE, lowered only as the migration lands,
//      so CI fails if any PR adds a raw template back.
//
// Named irreducible residuals (code_builder 4.13 API gaps — NOT migratable
// templates, reported not hidden): `Parameter.defaultTo` is `Code?`; there is no
// cast (`as`) expression node; no interpolated-string expression node (so a
// generated message with runtime `$depth`/`$indexVar` interpolation can only be a
// `Code(`); no bare `return;` statement node; and `Field.defaultValue` is an
// opaque String that cannot be parsed into an Expression. These bound the floor
// of the ratchet; the migration drives everything else to typed.
//
// Counting: `Code(` occurrences with comments stripped. `CodeExpression(` is not
// counted (it does not contain the `Code(` substring).
import 'dart:io';

import 'package:test/test.dart';

/// The committed ratchet ceiling for total raw `Code(` in the emission tree.
/// Lower it only in the same change that reduces the count (never to silence a
/// failure without doing the migration).
const int _baselineTotalCode = 270;

/// Walks up from [Directory.current] to the zorphy package root.
Directory _packageRoot() {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/pubspec.yaml').existsSync() &&
        Directory('${dir.path}/lib/src/emission').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      fail('could not locate the zorphy package root above '
          '${Directory.current.path}');
    }
    dir = parent;
  }
}

/// Counts raw `Code(` occurrences in the absolute file [path], comments stripped.
int _countRawCodeFile(String path) {
  final src = File(path).readAsStringSync();
  final noBlockComments = src.replaceAll(RegExp(r'/\*.*?\*/'), '');
  final noComments = noBlockComments.replaceAll(RegExp(r'//[^\n]*'), '');
  var count = 0;
  var from = 0;
  while (true) {
    final idx = noComments.indexOf('Code(', from);
    if (idx < 0) break;
    count++;
    from = idx + 4;
  }
  return count;
}

/// Counts raw `Code(` occurrences on lines that do NOT also contain
/// `defaultTo` — i.e. the templates that must be typed, excluding the
/// API-irreducible `Parameter.defaultTo` `Code?` values.
int _countNonDefaultToCode(String path) {
  final src = File(path).readAsStringSync();
  final noBlockComments = src.replaceAll(RegExp(r'/\*.*?\*/'), '');
  final noComments = noBlockComments.replaceAll(RegExp(r'//[^\n]*'), '');
  var count = 0;
  for (final line in noComments.split('\n')) {
    if (line.contains('Code(') && !line.contains('defaultTo')) count++;
  }
  return count;
}

/// Counts raw `Code(` in every Dart file under [dir] (absolute dir, recursive).
int _countDir(String dirPath) {
  var total = 0;
  for (final entity in Directory(dirPath).listSync(recursive: true)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      total += _countRawCodeFile(entity.path);
    }
  }
  return total;
}

int _countEmissionTree() =>
    _countDir('${_packageRoot().path}/lib/src/emission');

int _countFile(String relativePath) => _countRawCodeFile(
      '${_packageRoot().path}/lib/src/emission/$relativePath',
    );

int _countNonDefaultToFile(String relativePath) => _countNonDefaultToCode(
      '${_packageRoot().path}/lib/src/emission/$relativePath',
    );

void main() {
  group('raw Code( ratchet (#1580)', () {
    test('emit_stage.dart non-defaultTo templates are typed (0 raw Code())',
        () {
      final count = _countNonDefaultToFile('boundary_codec_emitter/emit_stage.dart');
      expect(
        count,
        0,
        reason: 'emit_stage.dart return bodies must build via typed code_builder '
            'AST, not raw Code(...) string templates (#1580). The '
            'Parameter.defaultTo values are an API-irreducible Code? gap and '
            'excluded. Found $count non-defaultTo raw Code(.',
      );
    });

    test('emission tree raw Code( count is ratcheted (<= baseline)', () {
      final total = _countEmissionTree();
      expect(
        total,
        lessThanOrEqualTo(_baselineTotalCode),
        reason: 'raw Code( in lib/src/emission/** is $total, above the '
            'ratcheted baseline $_baselineTotalCode. Migrate the new templates '
            'to typed code_builder AST (#1580) — do not add raw Code( templates.',
      );
    });
  });
}