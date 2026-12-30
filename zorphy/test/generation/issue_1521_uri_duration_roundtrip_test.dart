// Tests for ISSUE-1521 (arrrrny/zorphy#1521): the acceptance item from
// #1435 that PR #1468 did not cover — a generated intent carrying
// Uri/Duration/DateTime? collections must round-trip toWire()/fromWire() and
// produce a deterministic intentDigest(), and a user-declared
// `class Duration` / `class Uri` must stay fail-closed (ZORPHY_E004).
//
// Runtime tests, not string assertions: the emitted surface is written to a
// temp package inside this one, compiled and EXECUTED with `dart run`, and
// every criterion is asserted against the running generated code — the wire
// must be JSON-encodable (no raw Duration/Uri/DateTime elements leaking out),
// the round-trip must preserve values, and the digest must be deterministic.
// A non-encodable element makes `jsonEncode` throw inside the program, which
// fails the test with the emitted stderr.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// This file's own temporary root — distinct from the shared
/// `test/.intent_emitter_tmp` root that `polymorphic_intent_digest_test.dart`
/// uses, so the two files' `tearDownAll` handlers cannot delete each
/// other's live fixtures when CI runs them concurrently (concurrency two).
/// `tearDownAll` removes only this root.
final _tmpRoot = Directory('test/.intent_emitter_tmp_1522');

/// Resolves [sources] into a [PolymorphicIr], exactly the way the generator
/// sees a library — resolved analyzer elements, no string scanning.
Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/intents.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  try {
    final resolved =
        await collection
                .contextFor(libraryPath)
                .currentSession
                .getResolvedLibrary(libraryPath)
            as ResolvedLibraryResult;
    final ir = HierarchyResolver.resolveLibrary(resolved.element);
    return ir;
  } finally {
    await collection.dispose();
  }
}

/// Emits [ir]'s intent surface, writes it next to [sources] and runs [body]
/// as a test program, returning the program's stdout. The program imports
/// `dart:convert` so the wire's JSON-encodability is asserted by executing it.
Future<String> _runEmitted(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  final emitted =
      '${IntentEmitter().emitIntents(ir)}\n\n'
      '${ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs())}\n\n'
      '${ZorphyEmitter().emitSpecs(const PolymorphicClassEmitter().sentinelDeclarations())}';

  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('run_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final program =
      '''
$_annotationImport
import 'dart:convert';
import 'dart:io';

$emitted

void main() {
  stdout.writeln('==BEGIN==');
$body
  stdout.writeln('==END==');
}
''';
  File('${fixture.path}/main.dart').writeAsStringSync(program);

  final result = await Process.run(Platform.resolvedExecutable, [
    'run',
    '${fixture.path}/main.dart',
  ], workingDirectory: fixture.path);
  if (result.exitCode != 0) {
    fail(
      'emitted program failed (exit ${result.exitCode})\n'
      '--- stdout ---\n${result.stdout}\n'
      '--- stderr ---\n${result.stderr}\n'
      '--- emitted ---\n$emitted',
    );
  }
  final out = result.stdout as String;
  final begin = out.indexOf('==BEGIN==');
  final end = out.indexOf('==END==');
  if (begin < 0 || end < 0) {
    fail('emitted program produced no marker block\n$out\n$emitted');
  }
  return out.substring(begin + '==BEGIN=='.length, end).trim();
}

Map<String, String> _lines(String out) => <String, String>{
  for (final line in out.split('\n'))
    if (line.contains('='))
      line.substring(0, line.indexOf('=')): line.substring(
        line.indexOf('=') + 1,
      ),
};

/// An intent whose payload is exactly the Uri/Duration/DateTime? collection
/// shape from #1435: nullable collection elements (the #1468 codec path) plus
/// a non-nullable Uri list and a nullable DateTime map value.
const _collections =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$CollectionsIntent {
  List<Uri> get endpoints;
  List<Duration?> get timeouts;
  Map<String, DateTime?> get windows;
}
''';

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('#1521 — Uri/Duration/DateTime? collections round-trip and digest', () {
    test('the collection intent resolves with no diagnostics', () async {
      final ir = await _resolve({'intents.dart': _collections});
      expect(ir.hasErrors, isFalse);
      expect(ir.diagnostics, isEmpty);
    });

    test('toWire() is JSON-encodable, fromWire() round-trips, digest is '
        'deterministic', () async {
      final ir = await _resolve({'intents.dart': _collections});

      final out = await _runEmitted(
        ir,
        {'intents.dart': _collections},
        '''
  final a = CollectionsIntent(
    endpoints: [
      Uri.parse('https://a.example/1'),
      Uri.parse('https://b.example/2'),
    ],
    timeouts: [Duration(seconds: 30), null],
    windows: {'day': DateTime.utc(2026, 1, 2), 'night': null},
  );

  // jsonEncode throws (JsonUnsupportedObjectError) if any element of the
  // wire is a raw Duration/Uri/DateTime instead of its canonical JSON form —
  // that is exactly what intentDigest() must be able to hash.
  final wire = a.toWire();
  final json = jsonEncode(wire);
  stdout.writeln('json=' + json);

  final back = CollectionsIntent.fromWire(wire).getOrThrow();
  stdout.writeln(
      'endpointsRoundtrip=' +
          (back.endpoints.map((u) => u.toString()).join(',') ==
              a.endpoints.map((u) => u.toString()).join(',')
              ? 'true'
              : 'false'));
  stdout.writeln(
      'timeoutsRoundtrip=' +
          ((back.timeouts.length == a.timeouts.length) &&
                  back.timeouts[0] == a.timeouts[0] &&
                  back.timeouts[1] == null
              ? 'true'
              : 'false'));
  stdout.writeln(
      'windowsRoundtrip=' +
          ((back.windows['day'] == a.windows['day']) &&
                  back.windows['night'] == null
              ? 'true'
              : 'false'));
  // The nullable map entry must SURVIVE as a key with a null value: a
  // fromWire() that dropped 'night' would still pass windowsRoundtrip (the
  // missing key reads back as null), so assert the complete map instead.
  stdout.writeln(
      'windowsCompleteRoundtrip=' +
          ((back.windows.length == a.windows.length) &&
                  back.windows.containsKey('night') &&
                  back.windows['night'] == null &&
                  back.windows['day'] == a.windows['day']
              ? 'true'
              : 'false'));

  // Deterministic digest: same intent → same digest; different value → a
  // different one; and the digest must not throw on the collection payload.
  final again = CollectionsIntent(
    endpoints: [
      Uri.parse('https://a.example/1'),
      Uri.parse('https://b.example/2'),
    ],
    timeouts: [Duration(seconds: 30), null],
    windows: {'day': DateTime.utc(2026, 1, 2), 'night': null},
  );
  final changed = CollectionsIntent(
    endpoints: [Uri.parse('https://a.example/1')],
    timeouts: [Duration(seconds: 31), null],
    windows: {'day': DateTime.utc(2026, 1, 3), 'night': null},
  );
  stdout.writeln('digestStable=' +
      (a.intentDigest() == again.intentDigest() ? 'true' : 'false'));
  stdout.writeln('digestDiffers=' +
      (a.intentDigest() != changed.intentDigest() ? 'true' : 'false'));
  stdout.writeln('digest=' + a.intentDigest());
''',
      );

      final lines = _lines(out);

      // The wire carries Uri as String, Duration as int microseconds (with
      // null preserved) and DateTime as ISO-8601 String (with null
      // preserved) — nothing but JSON-encodable values.
      expect(lines['json'], contains('"endpoints"'));
      expect(lines['json'], contains('https://a.example/1'));
      expect(lines['json'], contains('"timeouts"'));
      expect(lines['json'], contains('30000000')); // 30s in µs
      expect(lines['json'], contains('null'));
      expect(lines['json'], contains('2026-01-02T00:00:00.000Z'));

      expect(lines['endpointsRoundtrip'], 'true');
      expect(lines['timeoutsRoundtrip'], 'true');
      expect(lines['windowsRoundtrip'], 'true');
      expect(
        lines['windowsCompleteRoundtrip'],
        'true',
        reason:
            'the nullable map entry must survive as a key with a null '
            'value, not be dropped by fromWire()',
      );
      expect(lines['digestStable'], 'true');
      expect(lines['digestDiffers'], 'true');
      expect(lines['digest'], matches(RegExp(r'^[0-9a-f]{64}$')));
    });
  });

  group('#1521 — user-declared class Duration/Uri stays fail-closed', () {
    test('a user-declared class Duration is rejected (ZORPHY_E004)', () async {
      final ir = await _resolve({
        'intents.dart':
            '''
$_annotationImport
part 'intents.zorphy.dart';

class Duration {
  final int micros;
  const Duration(this.micros);
}

@ZorphyIntent(replaySafe: true)
abstract class \$BadIntent {
  Duration get d;
}
''',
      });
      expect(ir.hasErrors, isTrue);
      expect(
        ir.diagnostics.map((d) => d.codeName),
        contains('ZORPHY_E004'),
        reason:
            'a user-declared Duration is not the dart:core type and must '
            'fail closed, not be admitted by display name',
      );
    });

    test('a user-declared class Uri is rejected (ZORPHY_E004)', () async {
      final ir = await _resolve({
        'intents.dart':
            '''
$_annotationImport
part 'intents.zorphy.dart';

class Uri {
  final String scheme;
  const Uri(this.scheme);
}

@ZorphyIntent(replaySafe: true)
abstract class \$BadIntent {
  Uri get u;
}
''',
      });
      expect(ir.hasErrors, isTrue);
      expect(
        ir.diagnostics.map((d) => d.codeName),
        contains('ZORPHY_E004'),
        reason:
            'a user-declared Uri is not the dart:core type and must fail '
            'closed, not be admitted by display name',
      );
    });
  });
}
