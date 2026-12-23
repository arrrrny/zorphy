// Tests for ISSUE-014 (arrrrny/zorphy#189): polymorphic `@ZorphyIntent`
// hierarchies with per-leaf `replaySafe` and a canonical SHA-256
// `intentDigest()`.
//
// These are RUNTIME tests, not shape assertions on a string: the emitter's
// output is written to a temp package, compiled and EXECUTED, and every
// acceptance criterion is asserted against the running generated code —
// exhaustive `switch` dispatch, per-leaf `replaySafe`, and deterministic
// 64-character digests that follow the intent's meaning and nothing else.
//
// Coverage:
//   - a sealed root with a `false` baseline and one `true` leaf override;
//   - an abstract intermediate leaf adding a field, so `toWire`/digest must
//     include inherited AND own fields;
//   - an exhaustive `switch (intent)` over the sealed root;
//   - determinism, name-sensitivity, field-sensitivity and order-independence
//     of `ZorphyIntentDigest.compute`;
//   - a standalone (non-polymorphic) `@ZorphyIntent`;
//   - the emitter's structural rules: code_builder only, no `StringBuffer`.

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
import 'package:zorphy_annotation/zorphy_annotation.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Every test fixture and emitted program is written under here; a single
/// `tearDownAll` removes it so repeated runs do not accumulate
/// `fixture_*`/`run_*` directories on disk or in CI.
final _tmpRoot = Directory('test/.intent_emitter_tmp');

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

/// The polymorphic fixture the issue's contract section describes.
const _polymorphic =
    '''
$_annotationImport
part 'intents.zorphy.dart';

// Dollar-prefixed names are the DECLARATIONS; generated classes strip
// prefix, which is why the runtime assertions below name `ProductIntent` etc.
@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$ProductIntent {}

@ZorphyIntent(replaySafe: false)
abstract class \$DeleteProductIntent implements \$ProductIntent {
  String get reason;
}
''';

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

/// An intent with a nullable field, to prove a nullable field stays optional in
/// the generated constructor (finding: every field was `required`).
const _nullable =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$NoteIntent {
  String get id;
  String? get note;
}
''';

/// An intent with a raw `@ZorphyEntity` field — no canonical command wire form
/// (issue #600 keeps this fail-closed) — the resolver must reject it at
/// generation (ZORPHY_E004).
const _unencodable =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Widget {
  String get id;
}

@ZorphyIntent(replaySafe: true)
abstract class \$StampIntent {
  \$Widget get widget;
}
''';

/// An intent with a field named after the default discriminator (`kind`) — the
/// resolver must reject it at generation (ZORPHY_E005).
const _collision =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ClashIntent {
  String get kind;
}
''';

/// #1273: a durable intent whose identity is the declared subset
/// (`target`, `refreshKey`) while `requestSlots` must survive the wire for
/// crash recovery but stay out of `intentDigest()`.
const _digestIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target, #refreshKey])
abstract class \$ScrapePageIntent {
  String get target;
  String get refreshKey;
  @ZorphyField(includeInDigest: false)
  List<String> get requestSlots;
}
''';

/// #1273: an `identity` symbol that names no payload field.
const _badIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#missing])
abstract class \$BadIntent {
  String get id;
}
''';

/// #1273: an `identity` symbol that names an ignored field.
const _ignoredIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#hidden])
abstract class \$IgnoredIntent {
  @ZorphyField(ignore: true)
  String get hidden;
}
''';

/// #1273: a redacted secret that would enter the identity digest.
const _leakyRedacted =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$LeakyIntent {
  String get id;
  @ZorphyRedacted()
  String get token;
}
''';

/// #1273: the same secret, explicitly excluded from the digest.
const _scopedRedacted =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ScopedIntent {
  String get id;
  @ZorphyRedacted()
  @ZorphyField(includeInDigest: false)
  String get token;
}
''';

/// #1273: an identity declared on the ROOT is inherited whole, so it scopes
/// every leaf's digest even though the leaf declares none of its own.
const _inheritedIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$TargetIntent {
  String get target;
  String get noise;
}

@ZorphyIntent(replaySafe: true)
abstract class \$RefineTargetIntent implements \$TargetIntent {
  String get extra;
}
''';

/// #1273: a secret inherited from the base, re-included by the LEAF's own
/// `identity` (inheritance is whole-list, so the base's exclusion does not
/// protect the leaf).
const _inheritedLeakyRedacted =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#id])
abstract class \$ScopedBaseIntent {
  String get id;
  @ZorphyRedacted()
  String get token;
}

@ZorphyIntent(replaySafe: true, identity: [#token])
abstract class \$LeakyLeafIntent implements \$ScopedBaseIntent {
  String get extra;
}
''';

/// #1273: an `identity` symbol naming a name the leaf COMPUTES (#972): the
/// emitter drops it from the payload, so it can never enter the digest.
const _computedIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$SlotsBaseIntent {
  String get slots;
}

@ZorphyIntent(replaySafe: true, identity: [#slots])
abstract class \$ComputedSlotsIntent implements \$SlotsBaseIntent {
  @override
  String get slots => 'computed';
}
''';

/// #1273: an `identity` symbol contradicted by
/// `@ZorphyField(includeInDigest: false)`.
const _excludedIdentity =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#hidden])
abstract class \$ExcludedIntent {
  String get id;
  @ZorphyField(includeInDigest: false)
  String get hidden;
}
''';

/// Emits [ir]'s intent surface, writes it next to [sources] and runs [body]
/// as a test program, returning the program's stdout.
///
/// This is what makes the test a runtime test: the emitted text is compiled by
/// the real Dart VM and its behaviour is what gets asserted. A structural
/// bug the emitter could hide from a string matcher — a wrong `intentName`, a
/// missing inherited field, a non-exhaustive switch — fails here.
Future<String> _runEmitted(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  // Since #232 the intent surface carries `fromWire`, whose decode bodies
  // call the shared boundary helpers (`_boundaryAs`, `_boundaryDescribe`, …).
  // The production composition supplies them once per library through
  // `ArchetypeComposer`, and since #1137 it also supplies the library-level
  // `_sentinel` pair a `copyWith` carrier references for a nullable/dynamic
  // payload field; this hand-rolled harness mirrors both by appending them
  // here. The full sets are emitted (not the used-only variants) because the
  // probe compiles with `dart run`, where an unreferenced helper is a
  // warning, never a failure.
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
  // The generated surface needs the hand-written declarations it names, and
  // the digest it calls, so the program imports the annotation package.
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
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('#189 — polymorphic intent hierarchy', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve({'intents.dart': _polymorphic});
    });

    test('the hierarchy resolves with a root and two instantiable leaves', () {
      final root = ir.rootFor('ProductIntent');
      expect(root, isNotNull, reason: 'the sealed root must resolve');
      expect(root!.isSealedRoot, isTrue);

      // Leaf-ness follows the SUBTREE: zorphy's hand-written declaration is
      // always `abstract class $X` and the generated `X` is concrete unless
      // something further implements it, so a node with no subtypes is the
      // instantiable one whatever keyword its declaration carries.
      final leaves = [
        ...root.directSubTypes,
        for (final child in root.directSubTypes) ...child.directSubTypes,
      ].where((n) => n.directSubTypes.isEmpty).toList();
      expect(
        leaves.map((n) => n.cleanName),
        unorderedEquals(['InspectProductIntent', 'DeleteProductIntent']),
      );

      expect(root.replaySafe, isFalse, reason: 'the root baseline is false');
      expect(
        leaves.map((n) => n.replaySafe),
        unorderedEquals([true, false]),
        reason: 'each leaf keeps its own replaySafe decision',
      );
    });

    test('emits per-leaf replaySafe, intentName, intentDigest and toWire', () {
      final emitted = IntentEmitter().emitIntents(ir);
      for (final name in ['InspectProductIntent', 'DeleteProductIntent']) {
        expect(
          emitted,
          contains('class $name'),
          reason: '$name must be emitted',
        );
      }
      // A leaf's replaySafe comes from its OWN annotation, never the root's.
      expect(
        emitted,
        matches(
          RegExp(
            r'class InspectProductIntent[\s\S]*?bool get replaySafe => true;',
          ),
        ),
      );
      expect(
        emitted,
        matches(
          RegExp(
            r'class DeleteProductIntent[\s\S]*?bool get replaySafe => false;',
          ),
        ),
      );
      expect(emitted, contains('String get intentName =>'));
      expect(emitted, contains('String intentDigest() =>'));
      // The intent `toWire` carries the same recursion bound an entity codec
      // that embeds it forwards (issue #384).
      expect(
        emitted,
        contains(
          'Map<String, Object?> toWire({int depth = 0, int maxDepth = 64})',
        ),
      );
    });

    test('the emitted hierarchy runs: dispatch, replaySafe and digests', () async {
      final out = await _runEmitted(
        ir,
        {'intents.dart': _polymorphic},
        '''
  final inspect = InspectProductIntent(productId: 'p-1');
  final delete = DeleteProductIntent(productId: 'p-1', reason: 'duplicate');

  // Exhaustive Dart 3 switch over the SEALED root: the compiler proves the
  // dispatch covers every leaf, and the bodies are the leaves' own surface.
  final labels = <ProductIntent>[inspect, delete].map((intent) {
    return switch (intent) {
      InspectProductIntent() => 'inspect:' + intent.intentName,
      DeleteProductIntent() => 'delete:' + intent.intentName,
    };
  }).join(',');

  stdout.writeln('labels=' + labels);
  stdout.writeln('inspectSafe=' + inspect.replaySafe.toString());
  stdout.writeln('deleteSafe=' + delete.replaySafe.toString());
  stdout.writeln('inspectDigest=' + inspect.intentDigest());
  stdout.writeln('deleteDigest=' + delete.intentDigest());
  stdout.writeln('inspectWire=' + inspect.toWire().toString());
  stdout.writeln('deleteWire=' + delete.toWire().toString());
  stdout.writeln('again=' + InspectProductIntent(productId: 'p-1').intentDigest());
  stdout.writeln('other=' + InspectProductIntent(productId: 'p-2').intentDigest());
  stdout.writeln('deleteOther=' +
      DeleteProductIntent(productId: 'p-1', reason: 'obsolete').intentDigest());
''',
      );

      final lines = <String, String>{
        for (final line in out.split('\n'))
          if (line.contains('='))
            line.substring(0, line.indexOf('=')): line.substring(
              line.indexOf('=') + 1,
            ),
      };

      // `intentName` is the DECLARED identity name (zorphy#844): the generated
      // class name by default, owned by the IR so the descriptor and the class
      // a receiver verifies can never disagree. It is deliberately NOT the
      // hierarchy's snake_case discriminator tag.
      expect(
        lines['labels'],
        'inspect:InspectProductIntent,delete:DeleteProductIntent',
      );
      expect(lines['inspectSafe'], 'true', reason: 'leaf overrides the root');
      expect(lines['deleteSafe'], 'false');

      final inspectDigest = lines['inspectDigest']!;
      final deleteDigest = lines['deleteDigest']!;
      expect(inspectDigest, hasLength(64), reason: 'a SHA-256 hex digest');
      expect(inspectDigest, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(deleteDigest, hasLength(64));

      expect(
        lines['again'],
        inspectDigest,
        reason: 'the digest is a pure function of the intent',
      );
      expect(
        lines['other'],
        isNot(inspectDigest),
        reason: 'a different field value is a different intent',
      );
      expect(
        deleteDigest,
        isNot(inspectDigest),
        reason: 'same fields, different intent name: never colliding',
      );
      expect(
        lines['deleteOther'],
        isNot(deleteDigest),
        reason: 'the leaf own field participates in its digest',
      );

      // The wire form carries the inherited AND the leaf own fields, tagged
      // with the hierarchy's DISCRIMINATOR value (never the identity name).
      expect(lines['inspectWire'], contains('inspect_product'));
      expect(lines['inspectWire'], contains('productId: p-1'));
      expect(lines['deleteWire'], contains('delete_product'));
      expect(lines['deleteWire'], contains('reason: duplicate'));
    });

    test('the emitted surface is code_builder only — no StringBuffer', () {
      final source = File('lib/src/emission/intent_emitter.dart')
          .readAsStringSync();
      expect(
        source.contains('StringBuffer'),
        isFalse,
        reason:
            'issue #189 acceptance: all emission goes through '
            'package:code_builder',
      );
    });
  });

  group('#189 — standalone intent', () {
    test(
      'a non-polymorphic @ZorphyIntent still emits the full surface',
      () async {
        final ir = await _resolve({'intents.dart': _standalone});

        final out = await _runEmitted(
          ir,
          {'intents.dart': _standalone},
          '''
  final ping = PingIntent(nonce: 'n-1');
  stdout.writeln('name=' + ping.intentName);
  stdout.writeln('safe=' + ping.replaySafe.toString());
  stdout.writeln('digest=' + ping.intentDigest());
  stdout.writeln('wire=' + ping.toWire().toString());
''',
        );

        final lines = <String, String>{
          for (final line in out.split('\n'))
            if (line.contains('='))
              line.substring(0, line.indexOf('=')): line.substring(
                line.indexOf('=') + 1,
              ),
        };
        expect(lines['name'], 'PingIntent');
        expect(lines['safe'], 'true');
        expect(lines['digest'], matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(lines['wire'], contains('nonce: n-1'));
      },
    );
  });

  group('#189 — nullable payload field stays optional', () {
    test('a nullable field is not `required` in the constructor', () async {
      final ir = await _resolve({'intents.dart': _nullable});

      // Constructing without the nullable field must COMPILE and run: the
      // emitted constructor leaves `note` optional (finding: every field was
      // `required`, forcing `note: null` at every call site).
      final out = await _runEmitted(
        ir,
        {'intents.dart': _nullable},
        '''
  final withNote = NoteIntent(id: 'n-1', note: 'hi');
  final withoutNote = NoteIntent(id: 'n-2');
  stdout.writeln('a=' + withNote.toWire().toString());
  stdout.writeln('b=' + withoutNote.toWire().toString());
  stdout.writeln(
      'distinct=' + (withNote.intentDigest() != withoutNote.intentDigest()).toString());
''',
      );

      expect(out, contains('note: hi'));
      expect(out, contains('note: null'));
      expect(out, contains('distinct=true'));
    });
  });

  group('#189 — generation-time intent payload diagnostics', () {
    test('a field with no canonical JSON form is rejected (ZORPHY_E004)', () async {
      final ir = await _resolve({'intents.dart': _unencodable});
      expect(ir.hasErrors, isTrue);
      expect(
        ir.diagnostics.map((d) => d.codeName),
        contains('ZORPHY_E004'),
        reason:
            'a raw @ZorphyEntity intent field must fail generation, not replay',
      );
    });

    test(
      'a field named after the discriminator is rejected (ZORPHY_E005)',
      () async {
        final ir = await _resolve({'intents.dart': _collision});
        expect(ir.hasErrors, isTrue);
        expect(
          ir.diagnostics.map((d) => d.codeName),
          contains('ZORPHY_E005'),
          reason: 'a `kind` field must not silently drop the wire tag',
        );
      },
    );

    test('the canonical fixture raises neither diagnostic', () async {
      final ir = await _resolve({'intents.dart': _polymorphic});
      expect(
        ir.diagnostics.map((d) => d.codeName),
        isNot(contains('ZORPHY_E004')),
      );
      expect(
        ir.diagnostics.map((d) => d.codeName),
        isNot(contains('ZORPHY_E005')),
      );
    });
  });

  group('#189 — ZorphyIntentDigest canonical form', () {
    test('is a 64-char lowercase SHA-256 hex string', () {
      final digest = ZorphyIntentDigest.compute('inspect_product', {
        'productId': 'p-1',
      });
      expect(digest, hasLength(64));
      expect(digest, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('sorts field names alphabetically', () {
      final a = ZorphyIntentDigest.compute('delete_product', {
        'productId': 'p-1',
        'reason': 'duplicate',
      });
      final b = ZorphyIntentDigest.compute('delete_product', {
        'reason': 'duplicate',
        'productId': 'p-1',
      });
      expect(a, b, reason: 'map iteration order must not leak into the digest');
    });

    test('canonicalizes nested maps and lists recursively', () {
      final a = ZorphyIntentDigest.compute('x', {
        'avatar': {'width': 64, 'height': 32},
        'tags': ['a', 'b'],
      });
      final b = ZorphyIntentDigest.compute('x', {
        'avatar': {'height': 32, 'width': 64},
        'tags': ['a', 'b'],
      });
      expect(a, b);
    });

    test('separates the intent name from its fields', () {
      expect(
        ZorphyIntentDigest.compute('a', {'b': 'c'}),
        isNot(ZorphyIntentDigest.compute('b', {'a': 'c'})),
      );
    });

    test('an int and a double never canonicalize to the same bytes', () {
      expect(
        ZorphyIntentDigest.compute('x', {'n': 2}),
        isNot(ZorphyIntentDigest.compute('x', {'n': 2.0})),
      );
    });

    test('rejects a non-finite number instead of hashing a JSON null', () {
      expect(
        () => ZorphyIntentDigest.compute('x', {'n': double.nan}),
        throwsArgumentError,
      );
    });

    test('rejects a Set so iteration order cannot leak into the digest', () {
      // A `Set`'s order is not stable across hosts/runs, so accepting one as a
      // canonical List would make the same intent digest differently.
      expect(
        () => ZorphyIntentDigest.compute('x', {
          'tags': {1, 2, 3},
        }),
        throwsArgumentError,
      );
    });

    test('rejects a non-String map key with an ArgumentError', () {
      // A bare `_TypeError` would escape the file's documented contract that a
      // non-encodable value throws `ArgumentError`. The non-String key lives in
      // a nested map, since the top-level fields map is typed `Map<String, ?>`.
      expect(
        () => ZorphyIntentDigest.compute('x', {
          'payload': <Object, Object?>{1: 'a'},
        }),
        throwsArgumentError,
      );
    });

    test('exposes the canonical payload behind the digest', () {
      expect(
        ZorphyIntentDigest.canonicalJson('inspect_product', {
          'productId': 'p-1',
        }),
        '{"fields":{"productId":"p-1"},"intentName":"inspect_product"}',
      );
    });
  });

  // #1273: identity-field scoping / digest exclusion. A field can stay on the
  // wire (the crash-recovery checkpoint) while being excluded from the
  // durable identity hash, so `intentDigest()` can match a `@ZfaDurableTask`
  // identity over `[#target, #refreshKey]`.
  group('#1273 — digest scoping', () {
    test('identity fields hash, excluded fields still round-trip', () async {
      final ir = await _resolve({'intents.dart': _digestIdentity});
      expect(
        ir.diagnostics.map((d) => d.codeName),
        isNot(anyOf(contains('ZORPHY_E009'), contains('ZORPHY_E010'))),
      );

      final out = await _runEmitted(
        ir,
        {'intents.dart': _digestIdentity},
        '''
  final a = ScrapePageIntent(
      target: 't', refreshKey: 'r', requestSlots: ['slot-a']);
  final b = ScrapePageIntent(
      target: 't', refreshKey: 'r', requestSlots: ['slot-b']);
  final c = ScrapePageIntent(
      target: 'u', refreshKey: 'r', requestSlots: ['slot-a']);
  final back = ScrapePageIntent.fromWire(a.toWire()).getOrThrow();
  stdout.writeln('same=' + (a.intentDigest() == b.intentDigest()).toString());
  stdout.writeln('changed=' + (a.intentDigest() != c.intentDigest()).toString());
  stdout.writeln('slots=' + back.requestSlots.join(','));
  stdout.writeln('roundtripDigest=' +
      (back.intentDigest() == a.intentDigest()).toString());
  stdout.writeln('wire=' + a.toWire().toString());
''',
      );

      expect(
        out,
        contains('same=true'),
        reason: 'a field outside the identity must not change the digest',
      );
      expect(
        out,
        contains('changed=true'),
        reason: 'an identity field must change the digest',
      );
      expect(
        out,
        contains('slots=slot-a'),
        reason: 'the excluded field still round-trips through toWire/fromWire',
      );
      expect(out, contains('roundtripDigest=true'));
      expect(out, contains('requestSlots: [slot-a]'));
    });

    test('an invalid identity symbol is a ZORPHY_E009 diagnostic', () async {
      final ir = await _resolve({'intents.dart': _badIdentity});
      expect(ir.hasErrors, isTrue);
      expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E009'));
    });

    test('an ignored identity field is a ZORPHY_E009 diagnostic', () async {
      final ir = await _resolve({'intents.dart': _ignoredIdentity});
      expect(ir.hasErrors, isTrue);
      expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E009'));
    });

    test(
      'a redacted field in the digest is a ZORPHY_E010 diagnostic',
      () async {
        final ir = await _resolve({'intents.dart': _leakyRedacted});
        expect(ir.hasErrors, isTrue);
        expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E010'));
      },
    );

    test('a redacted field excluded from the digest is accepted', () async {
      final ir = await _resolve({'intents.dart': _scopedRedacted});
      expect(
        ir.diagnostics.map((d) => d.codeName),
        isNot(anyOf(contains('ZORPHY_E009'), contains('ZORPHY_E010'))),
      );
    });

    test('a root identity is inherited by every leaf', () async {
      final ir = await _resolve({'intents.dart': _inheritedIdentity});
      expect(
        ir.diagnostics.map((d) => d.codeName),
        isNot(anyOf(contains('ZORPHY_E009'), contains('ZORPHY_E010'))),
      );

      final out = await _runEmitted(
        ir,
        {'intents.dart': _inheritedIdentity},
        '''
  final a = RefineTargetIntent(target: 't', noise: 'n1', extra: 'e1');
  final b = RefineTargetIntent(target: 't', noise: 'n2', extra: 'e2');
  final c = RefineTargetIntent(target: 'u', noise: 'n1', extra: 'e1');
  stdout.writeln('same=' + (a.intentDigest() == b.intentDigest()).toString());
  stdout.writeln('changed=' + (a.intentDigest() != c.intentDigest()).toString());
''',
      );
      expect(
        out,
        contains('same=true'),
        reason: 'the inherited identity excludes every non-identity field',
      );
      expect(
        out,
        contains('changed=true'),
        reason: 'the inherited identity field still changes the digest',
      );
    });

    test(
      'an identity naming a computed member is a ZORPHY_E009 diagnostic',
      () async {
        final ir = await _resolve({'intents.dart': _computedIdentity});
        expect(ir.hasErrors, isTrue);
        expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E009'));
      },
    );

    test(
      'an includeInDigest:false identity field is a ZORPHY_E009 diagnostic',
      () async {
        final ir = await _resolve({'intents.dart': _excludedIdentity});
        expect(ir.hasErrors, isTrue);
        expect(ir.diagnostics.map((d) => d.codeName), contains('ZORPHY_E009'));
      },
    );

    test('an inherited redacted field re-included by a leaf identity is '
        'a ZORPHY_E010 diagnostic', () async {
      final ir = await _resolve({'intents.dart': _inheritedLeakyRedacted});
      final e010 = ir.diagnostics
          .where((d) => d.codeName == 'ZORPHY_E010')
          .toList();
      expect(e010, hasLength(1));
      expect(e010.single.nodeName, r'$LeakyLeafIntent');
    });
  });
}
