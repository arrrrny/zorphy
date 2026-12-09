// Tests for arrrrny/zorphy#844 (ZRP-W2, epic #847): the generated
// `ZorphyIntentDescriptor<I>` — a declared `intentName` + `replaySafe` on the
// descriptor, so the replay-safety decision the annotation requires is READ at
// runtime instead of being made a second time by hand at the registration site.
//
// These are RUNTIME tests, not shape assertions on a string: the emitter's
// output is written to a temp package and EXECUTED, and every acceptance
// criterion is asserted against the running generated code.
//
// Coverage:
//   - every `@ZorphyIntent` (standalone, sealed root, abstract intermediate,
//     concrete leaf) carries a `static const descriptor`;
//   - `descriptor.replaySafe` equals the annotation's own value, per leaf, and
//     equals the instance getter the intent already exposes — the two cannot
//     disagree because both read one IR value;
//   - `intentName` defaults to the declared wire name derived from the class
//     name and is overridable through `@ZorphyIntent(name: …)`;
//   - `descriptor.fromWire` and the entity-style static `fromWire` agree for the
//     same payload, and an unknown discriminator is a `BoundaryErr`;
//   - the emitted identity surface never reads `runtimeType.toString()`.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emitters/intent_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Every fixture and emitted program is written under here; a single
/// `tearDownAll` removes it so repeated runs do not accumulate
/// `fixture_*`/`run_*` directories on disk or in CI.
final _tmpRoot = Directory('test/.intent_descriptor_tmp');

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
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// A standalone intent: one class, no hierarchy, still an intent.
const _standalone =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$PingIntent {
  String get nonce;
}
''';

/// A sealed root with a `false` baseline and a `true` leaf override, so
/// `descriptor.replaySafe` must follow each LEAF's own decision — the exact
/// disagreement a second hand-written registration introduces.
const _polymorphic =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$ProductIntent {}
''';

/// The declared wire name of an intent, overridden through the annotation.
const _named =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, name: 'refreshListings')
abstract class \$RefreshIntent {
  String get channel;
}
''';

/// A hierarchy LEAF that declares its own wire `name:`: the descriptor, the
/// instance getter and the dispatch discriminator must all read the SAME
/// declared value.
const _polymorphicNamed =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true, name: 'inspectProductAlias')
abstract class \$InspectProductIntent implements \$ProductIntent {}
''';

/// A payload occupying the first two descriptor names, so the registry must
/// walk to `$$descriptor` instead of emitting a duplicate member.
const _descriptorCollision =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ClashIntent {
  String get descriptor;
  String get intentDescriptor;
}
''';

/// A payload occupying EVERY descriptor name: the registry is dropped (field
/// and class) rather than emitting an uncompilable class.
const _descriptorNamesExhausted =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$SaturatedIntent {
  String get descriptor;
  String get intentDescriptor;
  String get \$\$descriptor;
}
''';

/// A type-parameterized intent: its descriptor type cannot be named without
/// the argument, so it gets neither the field nor the class.
const _generic =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> {
  T get value;
}
''';

/// [out] as exact lines: `contains('name: ping')` on the raw output is a
/// PREFIX match (the emitted value is `ping_intent`), so it cannot catch a
/// descriptor reporting a wrong name. Splitting first makes every assertion a
/// whole-line equality.
List<String> _lines(String out) => out.split('\n');

/// Emits [ir]'s intent surface, writes it next to [sources] and runs [body]
/// as a test program, returning the program's stdout.
///
/// This is what makes the test a runtime test: the emitted text is compiled by
/// the real Dart VM and its behaviour is what gets asserted. A structural bug
/// the emitter could hide from a string matcher — a `descriptor` whose
/// `replaySafe` disagrees with the class, a `fromWire` that is not the class's
/// own — fails here.
Future<String> _runEmitted(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  // The intent surface carries `fromWire`, whose decode bodies call the shared
  // boundary helpers (`_boundaryAs`, `_boundaryDescribe`, …). The production
  // composition supplies them once per library through `ArchetypeComposer`;
  // this harness mirrors that by appending them here.
  final emitted =
      '${IntentEmitter().emitIntents(ir)}\n\n'
      '${ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs())}';

  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('run_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final program =
      '''
$_annotationImport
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

void main() {
  tearDownAll(() {
    if (_tmpRoot.existsSync()) _tmpRoot.deleteSync(recursive: true);
  });

  group('the annotation', () {
    test('@ZorphyIntent carries the declared wire name', () {
      const intent = ZorphyIntent(replaySafe: true, name: 'refreshListings');
      expect(intent.replaySafe, isTrue);
      expect(intent.name, 'refreshListings');
      // Unset stays unset: the generator falls back to the class name.
      expect(const ZorphyIntent(replaySafe: false).name, isNull);
    });

    test('ZorphyIntentDescriptor is the declared seam of an intent', () {
      // The interface names exactly the four members a registration site reads.
      final source = File(
        '../zorphy_annotation/lib/src/zorphy_intent_descriptor.dart',
      ).readAsStringSync();
      for (final member in [
        'String get intentName',
        'bool get replaySafe',
        'String get discriminator',
        'ZorphyBoundaryResult<I> fromWire(',
      ]) {
        expect(source, contains(member));
      }
    });
  });

  group('the emitted descriptor', () {
    test('every intent node carries a static const descriptor', () async {
      final ir = await _resolve({'intents.dart': _standalone});
      final emitted = IntentEmitter().emitIntents(ir);

      expect(emitted, contains('ZorphyIntentDescriptor<PingIntent>'));
      expect(emitted, contains('descriptor'));
      expect(emitted, contains('const _PingIntentDescriptor._()'));
      expect(
        emitted,
        contains('implements ZorphyIntentDescriptor<PingIntent>'),
      );
    });

    test('the identity surface never reads runtimeType', () async {
      final ir = await _resolve({'intents.dart': _polymorphic});
      final emitted = IntentEmitter().emitIntents(ir);

      // The wire name is a declared constant, so no identity path needs the
      // obfuscation-unstable `runtimeType.toString()`.
      expect(emitted, isNot(contains('runtimeType.toString()')));
    });

    test('descriptor.replaySafe and intentName match the class', () async {
      final ir = await _resolve({'intents.dart': _standalone});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _standalone},
        '''
  const descriptor = PingIntent.descriptor;
  final instance = PingIntent(nonce: 'n');
  stdout.writeln('name: \${descriptor.intentName}');
  stdout.writeln('replaySafe: \${descriptor.replaySafe}');
  stdout.writeln('discriminator: \${descriptor.discriminator}');
  stdout.writeln('instanceName: \${instance.intentName}');
  stdout.writeln('instanceReplaySafe: \${instance.replaySafe}');
''',
      );

      expect(_lines(out), contains('name: ping_intent'));
      expect(_lines(out), contains('replaySafe: true'));
      expect(_lines(out), contains('discriminator: kind'));
      expect(_lines(out), contains('instanceName: ping_intent'));
      expect(_lines(out), contains('instanceReplaySafe: true'));
    });

    test('a leaf keeps its OWN replaySafe decision', () async {
      final ir = await _resolve({'intents.dart': _polymorphic});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _polymorphic},
        '''
  stdout.writeln('root: \${ProductIntent.descriptor.replaySafe}');
  stdout.writeln('leaf: \${InspectProductIntent.descriptor.replaySafe}');
  stdout.writeln('leafName: \${InspectProductIntent.descriptor.intentName}');
''',
      );

      expect(_lines(out), contains('root: false'));
      expect(_lines(out), contains('leaf: true'));
      expect(_lines(out), contains('leafName: inspect_product_intent'));
    });

    test('a hierarchy leaf dispatches on its declared name', () async {
      final ir = await _resolve({'intents.dart': _polymorphicNamed});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _polymorphicNamed},
        '''
  final leaf = InspectProductIntent(productId: 'p');
  stdout.writeln('descriptor: \${InspectProductIntent.descriptor.intentName}');
  stdout.writeln('instance: \${leaf.intentName}');
  stdout.writeln('wire: \${leaf.toWire()['kind']}');
  final decoded = ProductIntent.fromWire(<String, Object?>{
    'kind': 'inspectProductAlias',
    'productId': 'p',
  });
  stdout.writeln('decoded: \${decoded.valueOrNull?.intentName}');
''',
      );

      // One declared value, four readers: descriptor, instance, encoder and
      // the dispatch decoder never derive a different name.
      expect(_lines(out), contains('descriptor: inspectProductAlias'));
      expect(_lines(out), contains('instance: inspectProductAlias'));
      expect(_lines(out), contains('wire: inspectProductAlias'));
      expect(_lines(out), contains('decoded: inspectProductAlias'));
    });

    test('the declared name overrides the derived one', () async {
      final ir = await _resolve({'intents.dart': _named});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _named},
        '''
  stdout.writeln('name: \${RefreshIntent.descriptor.intentName}');
  stdout.writeln('wire: \${RefreshIntent(channel: 'c').toWire()['kind']}');
  stdout.writeln('instance: \${RefreshIntent(channel: 'c').intentName}');
''',
      );

      expect(out, contains('name: refreshListings'));
      expect(out, contains('wire: refreshListings'));
      expect(out, contains('instance: refreshListings'));
    });

    test('a payload occupying two names registers as \$\$descriptor', () async {
      final ir = await _resolve({'intents.dart': _descriptorCollision});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _descriptorCollision},
        '''
  final intent = ClashIntent(descriptor: 'd', intentDescriptor: 'i');
  stdout.writeln('payload: \${intent.descriptor}/\${intent.intentDescriptor}');
  stdout.writeln('intentName: \${ClashIntent.\$\$descriptor.intentName}');
''',
      );

      expect(_lines(out), contains('payload: d/i'));
      expect(_lines(out), contains('intentName: clash_intent'));
    });

    test('a payload occupying every name emits no descriptor', () async {
      final ir = await _resolve({'intents.dart': _descriptorNamesExhausted});
      final emitted = IntentEmitter().emitIntents(ir);
      expect(emitted, isNot(contains('ZorphyIntentDescriptor')));
      expect(emitted, isNot(contains('_SaturatedIntentDescriptor')));

      // Dropping the registry must still leave a compiling class: the payload
      // names are ordinary fields, nothing is declared twice.
      final out = await _runEmitted(
        ir,
        {'intents.dart': _descriptorNamesExhausted},
        '''
  final intent = SaturatedIntent(
    descriptor: 'd',
    intentDescriptor: 'i',
    \$\$descriptor: 's',
  );
  stdout.writeln('payload: \${intent.descriptor}/'
      '\${intent.intentDescriptor}/\${intent.\$\$descriptor}');
''',
      );
      expect(_lines(out), contains('payload: d/i/s'));
    });

    test('a type-parameterized intent gets no descriptor', () async {
      final ir = await _resolve({'intents.dart': _generic});
      final emitted = IntentEmitter().emitIntents(ir);

      // The class cannot spell `ZorphyIntentDescriptor<BoxIntent<T>>` without
      // the argument, so neither the field nor the dead descriptor class is
      // emitted (today's generic-intent surface is already arity-broken).
      expect(emitted, contains('class BoxIntent'));
      expect(emitted, isNot(contains('ZorphyIntentDescriptor')));
      expect(emitted, isNot(contains('_BoxIntentDescriptor')));
    });

    test('descriptor.fromWire and the static fromWire agree', () async {
      final ir = await _resolve({'intents.dart': _standalone});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _standalone},
        '''
  final wire = <String, Object?>{'kind': 'ping', 'nonce': 'abc'};
  final viaDescriptor = PingIntent.descriptor.fromWire(wire);
  final viaStatic = PingIntent.fromWire(wire);
  stdout.writeln('descriptorIsOk: \${viaDescriptor.isOk}');
  stdout.writeln('staticIsOk: \${viaStatic.isOk}');
  stdout.writeln('sameNonce: \${viaDescriptor.valueOrNull?.nonce == "abc"}');
  stdout.writeln('sameDigest: '
      '\${viaDescriptor.valueOrNull?.intentDigest() == viaStatic.valueOrNull?.intentDigest()}');

  // The descriptor is a SEAM over the decoder, never a second one: the same
  // payload gets the same verdict from both entry points.
  final malformed = <String, Object?>{
    'kind': 'ping',
    'nonce': 42,
  };
  final malformedDescriptor = PingIntent.descriptor.fromWire(malformed);
  final malformedStatic = PingIntent.fromWire(malformed);
  stdout.writeln(
      'sameVerdict: \${malformedDescriptor.isOk == malformedStatic.isOk}');
  stdout.writeln('malformedIsErr: \${malformedDescriptor is! BoundaryOk}');
''',
      );

      expect(out, contains('descriptorIsOk: true'));
      expect(out, contains('staticIsOk: true'));
      expect(out, contains('sameNonce: true'));
      expect(out, contains('sameDigest: true'));
      expect(out, contains('sameVerdict: true'));
      expect(out, contains('malformedIsErr: true'));
    });

    test(
      'an unknown discriminator on a dispatch root is a BoundaryErr',
      () async {
        final ir = await _resolve({'intents.dart': _polymorphic});
        final out = await _runEmitted(
          ir,
          {'intents.dart': _polymorphic},
          '''
  final unknown = ProductIntent.descriptor.fromWire(<String, Object?>{
    'kind': 'nope',
    'productId': 'p',
  });
  stdout.writeln('descriptorIsErr: \${unknown is BoundaryErr<ProductIntent>}');
  final unknownStatic = ProductIntent.fromWire(<String, Object?>{
    'kind': 'nope',
    'productId': 'p',
  });
  stdout.writeln(
      'staticIsErr: \${unknownStatic is BoundaryErr<ProductIntent>}');
  final known = ProductIntent.descriptor.fromWire(<String, Object?>{
    'kind': 'inspect_product_intent',
    'productId': 'p',
  });
  stdout.writeln('knownIsOk: \${known.isOk}');
  stdout.writeln('knownReplaySafe: \${known.valueOrNull?.replaySafe}');
  stdout.writeln('knownName: \${known.valueOrNull?.intentName}');
''',
        );

        expect(out, contains('descriptorIsErr: true'));
        expect(out, contains('staticIsErr: true'));
        expect(out, contains('knownIsOk: true'));
        // The decoded leaf reports its OWN decision, which the descriptor also
        // reports — one annotation value, two readers.
        expect(out, contains('knownReplaySafe: true'));
        expect(out, contains('knownName: inspect_product_intent'));
      },
    );
  });
}
