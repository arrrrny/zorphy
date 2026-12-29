// Regression tests for arrrrny/zorphy#1451 — cross-emitter parity drifts.
//
// Each test fails on the unfixed tree for the reported reason and passes once
// the fix lands (bug mode: reproduce first, then green).
//
// All items drive the real generators through the composer (which emits the
// MockData + WireFixtures classes and the archetype: toString/toWire/copyWith),
// then compile and RUN the output so each assertion is behavioral.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';

/// Compiles [source] through the analyzer, resolves its hierarchy and returns
/// the composed emitter output (the generated `.zorphy.dart` body).
Future<String> _compose(String source) async {
  final root = Directory('test/.issue_1451_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final parent = fixture.parent;
    if (parent.existsSync()) parent.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

/// Runs [composed] with [body] as `main` inside `example/`; returns stdout.
String _run(String composed, String body) {
  Directory('example/.dart_tool').createSync(recursive: true);
  final directory = Directory('example/.dart_tool')
      .createTempSync('issue_1451_program_')
      .absolute;
  addTearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });
  final file = File('${directory.path}/program.dart')
    ..writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

$composed

void main() {
$body
}
''');
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    file.path,
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  return output;
}

/// The substring of [source] from [from] to the next occurrence of [stop]
/// (or the end), for a failure excerpt.
String _excerpt(String source, String from, String stop) {
  final start = source.indexOf(from);
  if (start < 0) return '(missing $from)';
  final end = source.indexOf(stop, start + from.length);
  return source.substring(start, end < 0 ? start + 400 : end);
}

const _wireNameSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $WireProbe {
  String get id;

  @ZorphyField(wireName: 'wireKey')
  String get dartKey;
}
''';

const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class $Uni {
  factory $Uni.a() = $UniA;
  factory $Uni.b() = $UniB;
}

class $UniA implements $Uni {
  final String v;
  const $UniA(this.v);
}

class $UniB implements $Uni {
  final int w;
  const $UniB(this.w);
}
''';

const _mapEnumSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

enum MyEnum { alpha, beta, gamma }

@ZorphyValue()
abstract class $MapHolder {
  Map<MyEnum, int> get counts;
}
''';

const _redactedIntentSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class $SecretIntent {
  @ZorphyRedacted()
  String get token;

  String get public;
}
''';

const _includeIfNullIntentSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class $NullIntent {
  @ZorphyField(includeIfNull: false)
  String? get optional;

  String get required;
}
''';

const _nullableIntentSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class $Inner {
  String get v;
}

@ZorphyIntent()
abstract class $NullableIntent {
  $Inner? get maybe;
  String get required;
}
''';

void main() {
  group('corruptMaps keys corruptions by the WIRE name (#1451)', () {
    test('corruptMaps corrupts the wireKey, not the dartKey', () async {
      final composed = await _compose(_wireNameSource);
      final out = _run(composed, '''
final maps = WireProbeWireFixtures.corruptMaps();
final corruptingWireKey = maps.where((m) => m['wireKey'] is int).toList();
if (corruptingWireKey.isEmpty) {
  print('NO_WIREKEY_CORRUPTION');
} else {
  print('HAS_WIREKEY_CORRUPTION');
}
''');
      expect(
        out.contains('HAS_WIREKEY_CORRUPTION'),
        isTrue,
        reason:
            'corruptMaps() must corrupt the WIRE key "wireKey" (not the '
            'Dart name "dartKey"). Output:\n$out',
      );
      expect(
        out.contains('NO_WIREKEY_CORRUPTION'),
        isFalse,
        reason: 'no corrupt map may leave the wire key valid. Output:\n$out',
      );
    });
  });

  group('_supportsWireFixtures covers state/value/union (#1451)', () {
    test('a union emits a WireFixtures class with corruptMaps', () async {
      final composed = await _compose(_unionSource);
      expect(
        composed.contains('UniWireFixtures'),
        isTrue,
        reason:
            'a union must emit a WireFixtures class (validMap/corruptMaps) '
            'once _supportsWireFixtures covers value/unions.',
      );
      expect(
        composed.contains('corruptMaps'),
        isTrue,
        reason: 'the union WireFixtures class must expose corruptMaps',
      );
    });
  });

  group('Map<Enum, V> seeds non-empty via enumElementTypes (#1451)', () {
    test('Map<MyEnum, int> seeds a non-empty map with an enum key', () async {
      final composed = await _compose(_mapEnumSource);
      // The composer does not emit the plain `enum MyEnum` (not a Zorphy
      // archetype), so the program declares it alongside the generated body.
      final out = _run('enum MyEnum { alpha, beta, gamma }\n$composed', '''
final m = MapHolderMockData.single(seed: 0).counts;
if (m.isEmpty) {
  print('MAP_IS_EMPTY');
} else {
  print('MAP_IS_FILLED keys=\${m.keys.map((e) => e.name).join(',')}');
}
''');
      expect(
        out.contains('MAP_IS_FILLED'),
        isTrue,
        reason:
            'Map<MyEnum, int> must seed a non-empty map with an enum key '
            '(enumElementTypes must be propagated). Output:\n$out',
      );
      expect(
        out.contains('MAP_IS_EMPTY'),
        isFalse,
        reason: 'the seeded Map<MyEnum, int> must not be empty. Output:\n$out',
      );
    });
  });

  group('IntentEmitter parity (#1451)', () {
    test('@ZorphyRedacted redacts in toString()', () async {
      final composed = await _compose(_redactedIntentSource);
      final out = _run(composed, '''
final i = SecretIntent(token: 's3cret-value', public: 'visible');
print(i.toString());
if (i.toString().contains('s3cret-value')) {
  print('LEAKS_SECRET');
} else {
  print('REDACTED_OK');
}
''');
      expect(
        out.contains('REDACTED_OK'),
        isTrue,
        reason:
            '@ZorphyRedacted must redact the value in toString(). '
            'Output:\n$out',
      );
      expect(
        out.contains('LEAKS_SECRET'),
        isFalse,
        reason:
            'the redacted token must not appear in toString(). '
            'Output:\n$out',
      );
    });

    test(
      '@ZorphyField(includeIfNull: false) omits a null key in toWire()',
      () async {
        final composed = await _compose(_includeIfNullIntentSource);
        final out = _run(composed, '''
final i = NullIntent(optional: null, required: 'r');
final wire = i.toWire();
if (wire.containsKey('optional')) {
  print('INCLUDES_NULL_KEY');
} else {
  print('OMITS_NULL_KEY');
}
''');
        expect(
          out.contains('OMITS_NULL_KEY'),
          isTrue,
          reason:
              '@ZorphyField(includeIfNull: false) must omit the key when '
              'null in toWire(). Output:\n$out',
        );
        expect(
          out.contains('INCLUDES_NULL_KEY'),
          isFalse,
          reason:
              'the includeIfNull:false key must not be emitted as null. '
              'Output:\n$out',
        );
      },
    );

    test('copyWith sentinel widens the interface for concrete nullable fields (#1387)', () async {
      final composed = await _compose(_nullableIntentSource);
      // #1387: the public `<Name>CopyWith` INTERFACE must widen a concrete
      // nullable field to `Object? = _sentinel` (matching the carrier) so the
      // interface itself can express "omitted keeps / null clears". The
      // unfixed tree types it as the narrowed `Inner? maybe` with no default.
      // (Excerpt the INTERFACE class — the carrier already carries the
      // sentinel, so a whole-output match would pass unfixed.)
      final iface = _excerpt(
        composed,
        'class NullableIntentCopyWith',
        'class _NullableIntentCopyWith',
      );
      expect(
        iface.contains('Object? maybe = _sentinel'),
        isTrue,
        reason:
            'the NullableIntentCopyWith INTERFACE must widen the concrete '
            'nullable field `maybe` to `Object? = _sentinel` (#1387). '
            'Unfixed tree types it as the narrowed `Inner? maybe`.\n'
            '--- generated interface ---\n$iface',
      );
      // And the behavior must hold through the carrier: omitted keeps, null clears.
      final out = _run(composed, '''
final inner = Inner.fromTrusted(v: 'x');
final i = NullableIntent(maybe: inner, required: 'r');
final kept = i.copyWith();
final cleared = i.copyWith(maybe: null);
final ok = (kept.maybe == inner) && (cleared.maybe == null);
print(ok ? 'SENTINEL_OK' : 'SENTINEL_BROKEN');
''');
      expect(
        out.contains('SENTINEL_OK'),
        isTrue,
        reason:
            'copyWith() must keep a concrete nullable field and '
            'copyWith(maybe: null) must clear it (#1387 sentinel widening). '
            'Output:\n$out',
      );
    });
  });
}
