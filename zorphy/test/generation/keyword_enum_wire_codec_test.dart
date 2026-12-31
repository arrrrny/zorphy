// arrrrny/zorphy#1719: boundary codecs decode/encode enums by Dart `name`,
// breaking keyword-escaped wire values (`LanguageCode.as$` wire `"as"`).
//
// This test builds a real fixture through the shared-part builder (the analyzer
// resolves the `Kw` enum, sees its `fromWire`/`toWire`, and the emitter must
// route the field through them) and runs a round trip. Before the fix, decoding
// `"as"` failed (`enumByName` finds no member named `as$`) and encoding emitted
// `"as$"` instead of `"as"`.
//
// The `Kw` enum declares BOTH halves (`fromWire(String)` + `toWire()`), so the
// emitter selects the wire codec; a plain name-wire enum (`Plain`) must keep
// working unchanged (AC2).

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

/// The keyword-escaped enum from the issue's own regression sketch, with a full
/// wire codec (`fromWire` + `toWire`). `as$`/`is$` are the Dart-escaped
/// identifiers for the reserved words `as`/`is`.
const _kwSource = r'''
enum Kw {
  as$('as'),
  is$('is'),
  ok('ok');

  const Kw(this.wire);
  final String wire;

  static Kw fromWire(String wire) => switch (wire) {
        'as' => Kw.as$,
        'is' => Kw.is$,
        'ok' => Kw.ok,
        _ => throw ArgumentError.value(wire, 'wire', 'unknown Kw wire value'),
      };

  String toWire() => wire;
}

/// A plain name-wire enum: must keep round-tripping by identifier (AC2).
enum Plain { alpha, beta }
''';

/// The consumer entity carrying the wire-custom enum in every position the
/// emitter changes: a scalar field, list elements, map values, and a map key.
const _modelSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'kw.dart';

part 'model.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Model {
  String get id;
  Kw get lang;
  Plain get plain;
  List<Kw> get tags;
  Map<String, Kw> get labelByLang;
  Map<Kw, int> get countByLang;
}
''';

Future<String> _buildModelPart(Directory dir) async {
  final LibraryElement root =
      await resolveSharedPartRoot(dir.path, 'model.dart');
  final buildStep = CapturingBuildStep(
    SingleLibraryResolver(root),
    {'lib/model.dart': 'd1'},
    inputId: AssetId('test_pkg', 'lib/model.dart'),
  );
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

const _probe = r'''
import 'kw.dart';
import 'model.dart';

var _failed = 0;

Model _decode(Map<String, Object?> raw) {
  final r = Model.fromWire(raw);
  if (!r.isOk) r.getOrThrow(); // throws the detailed BoundaryErr
  return r.valueOrNull!;
}

void _check(String name, void Function() body) {
  try {
    body();
    print('$name: OK');
  } catch (error) {
    _failed++;
    print('$name: FAIL: $error');
  }
}

void main() {
  _check('scalar decodes by wire value', () {
    if (_decode({
      'id': 'm1',
      'lang': 'as',
      'plain': 'beta',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    }).lang != Kw.as$) {
      throw StateError('lang did not decode to the escaped "as" member');
    }
  });

  _check('scalar keyword-escaped is (reserved word) decodes', () {
    if (_decode({
      'id': 'm2',
      'lang': 'is',
      'plain': 'alpha',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    }).lang != Kw.is$) {
      throw StateError('lang did not decode to the escaped "is" member');
    }
  });

  _check('encode writes the wire value, not the Dart name', () {
    final rebuilt = _decode({
      'id': 'm3',
      'lang': 'as',
      'plain': 'alpha',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    });
    final wire = rebuilt.toWire();
    if (wire['lang'] != 'as') {
      throw StateError('encoded lang = ${wire['lang']}, expected "as"');
    }
  });

  _check('list elements decode by wire value', () {
    final tags = _decode({
      'id': 'm4',
      'lang': 'ok',
      'plain': 'alpha',
      'tags': ['as', 'is', 'ok'],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    }).tags;
    if (tags.length != 3 ||
        tags[0] != Kw.as$ ||
        tags[1] != Kw.is$ ||
        tags[2] != Kw.ok) {
      throw StateError('tags = $tags');
    }
  });

  _check('map values decode by wire value and re-encode by wire value', () {
    final m = _decode({
      'id': 'm5',
      'lang': 'ok',
      'plain': 'alpha',
      'tags': const [],
      'labelByLang': {'as': 'is', 'ok': 'ok'},
      'countByLang': const <Kw, int>{},
    });
    final labels = m.labelByLang;
    if (labels['as'] != Kw.is$ || labels['ok'] != Kw.ok) {
      throw StateError('labelByLang = $labels');
    }
    final map = m.toWire()['labelByLang'] as Map;
    if (map['as'] != 'is') {
      throw StateError('encoded labelByLang["as"] = ${map['as']}, expected "is"');
    }
  });

  _check('enum map keys decode by wire value and re-encode by wire value', () {
    final m = _decode({
      'id': 'm6',
      'lang': 'ok',
      'plain': 'alpha',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': {'as': 5, 'is': 7},
    });
    final counts = m.countByLang;
    if (counts[Kw.as$] != 5 || counts[Kw.is$] != 7) {
      throw StateError('countByLang = $counts');
    }
    final map = m.toWire()['countByLang'] as Map;
    if (map['as'] != 5 || map['is'] != 7) {
      throw StateError('encoded countByLang = $map');
    }
  });

  _check('plain name-wire enum still round-trips by name (AC2)', () {
    final m = _decode({
      'id': 'm7',
      'lang': 'ok',
      'plain': 'beta',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    });
    if (m.plain != Plain.beta) {
      throw StateError('plain = ${m.plain}');
    }
    if (m.toWire()['plain'] != 'beta') {
      throw StateError('encoded plain = ${m.toWire()['plain']}, expected "beta"');
    }
  });

  _check('unknown wire value is a named violation, not a throw', () {
    final r = Model.fromWire({
      'id': 'm8',
      'lang': 'zz', // not a wire value and not a member name
      'plain': 'alpha',
      'tags': const [],
      'labelByLang': const <String, Kw>{},
      'countByLang': const <Kw, int>{},
    });
    if (r.isOk) {
      throw StateError('an unknown wire value was accepted');
    }
  });

  if (_failed == 0) print('ALL KEYWORD-ENUM WIRE CHECKS PASSED');
}
''';

void main() {
  test(
    'a keyword-escaped enum with a wire codec round-trips through the '
    'generated boundary codec (#1719)',
    () async {
      // Inside the package so the generated part's `package:` imports resolve
      // when the probe is run (same mechanism as the union-interface fixture).
      final root = Directory('test/.issue1719_kw_tmp').absolute
          ..createSync(recursive: true);
      final dir = root.createTempSync('fixture_');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      File('${dir.path}/kw.dart').writeAsStringSync(_kwSource);
      File('${dir.path}/model.dart').writeAsStringSync(_modelSource);
      // Build the entity's part with the real builder (the parser detects the
      // Kw wire codec; the emitter routes the field through fromWire/toWire).
      final part = await _buildModelPart(dir);
      File('${dir.path}/model.zorphy.dart').writeAsStringSync(part);
      File('${dir.path}/main.dart').writeAsStringSync(_probe);

      final result = Process.runSync(
        Platform.resolvedExecutable,
        ['run', 'main.dart'],
        workingDirectory: dir.path,
        stdoutEncoding: const SystemEncoding(),
        stderrEncoding: const SystemEncoding(),
      );
      final output = '${result.stdout}\n${result.stderr}';
      expect(result.exitCode, 0, reason: 'probe failed:\n$output');
      expect(output, contains('ALL KEYWORD-ENUM WIRE CHECKS PASSED'),
          reason: 'output:\n$output');
      expect(output, contains('scalar decodes by wire value: OK'));
      expect(output, contains('encode writes the wire value, not the Dart name: OK'));
      expect(
        output,
        contains('enum map keys decode by wire value and re-encode by wire value: OK'),
      );
    },
  );
}