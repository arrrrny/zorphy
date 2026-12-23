// Tests for ISSUE (arrrrny/zorphy#232): the intent boundary is completed with
// `fromWire`, deterministic `<Intent>MockData` seeds and
// `<Intent>WireFixtures`, and intent-valued nested fields decode through the
// boundary codec instead of travelling as raw wire values.
//
// Runtime tests, in the #189 style: the composed fragment (the production
// `ArchetypeComposer` output, not an emitter in isolation) is written into a
// temp package, compiled and EXECUTED, and every acceptance criterion of the
// issue is asserted against the running generated code.
//
// Coverage (the issue's acceptance gate):
//   - every intent leaf round-trips through `fromWire(intent.toWire())`;
//   - the sealed root dispatches on the discriminator and preserves each
//     leaf's own `replaySafe`/`intentName`/digest across the round trip;
//   - every `corruptMaps()` entry returns `BoundaryErr` with exact paths,
//     including the missing/unknown discriminator maps;
//   - seeded lists rotate deterministically across all intent subtypes;
//   - per-leaf `replaySafe` and digest stability survive a wire round trip;
//   - a standalone intent (no hierarchy) gets the same surface;
//   - an intent-valued field on an entity decodes through the intent's own
//     `fromWire` and encodes through its `toWire`.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.intent_wire_tmp');

/// Resolves [sources] the way the generator sees a library.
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

/// Composes [ir] through the production composer, writes the fragment next to
/// [sources] and runs [body] as a test program, returning its stdout.
///
/// The composed fragment is the REAL pipeline's output: classes, codecs, mock
/// fixtures and the shared boundary helpers, exactly as build_runner would
/// splice them into the library's shared part.
Future<String> _runComposed(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body, {
  String preamble = '',
}) async {
  final emitted = const ArchetypeComposer().compose(ir);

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

$preamble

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
      'composed program failed (exit ${result.exitCode})\n'
      '--- stdout ---\n${result.stdout}\n'
      '--- stderr ---\n${result.stderr}\n'
      '--- composed ---\n$emitted',
    );
  }
  final out = result.stdout as String;
  final begin = out.indexOf('==BEGIN==');
  final end = out.indexOf('==END==');
  if (begin < 0 || end < 0) {
    fail('composed program produced no marker block\n$out\n$emitted');
  }
  return out.substring(begin + '==BEGIN=='.length, end).trim();
}

/// The issue's consumer reproduction: a sealed intent root, two leaves with
/// their own `replaySafe` decisions, and a standalone intent with a nullable
/// field. `$Checkout` carries an intent-valued field, so the entity codec must
/// decode it through the intent's own `fromWire`.
const _fixtures =
    '''
$_annotationImport
part 'intents.zorphy.dart';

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

@ZorphyIntent(replaySafe: true)
abstract class \$PingIntent {
  String get nonce;
  String? get note;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Checkout {
  String get id;
  \$ProductIntent? get pending;
}

// #242 review: nullable collection elements/values must survive the wire
// round trip instead of being dropped by the decode guard.
@ZorphyIntent(replaySafe: false)
abstract class \$NullableCollectionsIntent {
  List<String?>? get items;
  Map<String, String?>? get labels;
}
''';

Map<String, String> _lines(String out) => {
  for (final line in out.split('\n'))
    if (line.contains('='))
      line.substring(0, line.indexOf('=')): line.substring(
        line.indexOf('=') + 1,
      ),
};

/// #600 — an intent carrying a `ZorphyPatch<Product>` aggregate mutation and a
/// `@ZorphyValue` command payload, round-tripped through the wire and a JSON
/// outbox hop.
const _commandFixtures =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
  String get name;
}

@ZorphyValue(discriminator: 'kind')
abstract class \$CommandData {
  String get note;
}

@ZorphyIntent(replaySafe: true)
abstract class \$AddProduct {
  ZorphyPatch<\$Product> get patch;
  \$CommandData get data;
  DateTime get at;
}
''';

/// arrrrny/zorphy#1277 — the contract package: a `@ZorphyValue` whose
/// generated class carries the full wire contract, in ANOTHER library than
/// the intent. The generated surface is hand-written here because this test
/// resolves two libraries without running build_runner; the shape matches what
/// the generator emits (`toWire({depth, maxDepth})` and a validating
/// `fromWire(raw, {mode, depth, maxDepth})`).
const _importedContractSource =
    '''
$_annotationImport

@ZorphyValue(discriminator: 'kind')
abstract class \$ScrapeTarget {
  String get host;
  int get port;
}

final class ScrapeTarget implements \$ScrapeTarget {
  @override
  final String host;
  @override
  final int port;
  ScrapeTarget({required this.host, required this.port});

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'host': host, 'port': port};

  static ZorphyBoundaryResult<ScrapeTarget> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final host = raw['host'];
    final port = raw['port'];
    if (host is! String || port is! int) {
      return BoundaryErr<ScrapeTarget>(
        targetType: 'ScrapeTarget',
        violations: <FieldViolation>[
          if (host is! String)
            FieldViolation(path: '/host', expected: 'String', actual: '\$host'),
          if (port is! int)
            FieldViolation(path: '/port', expected: 'int', actual: '\$port'),
        ],
      );
    }
    return BoundaryOk<ScrapeTarget>(ScrapeTarget(host: host, port: port));
  }
}
''';

/// The intent library imports the contract and names the value BOTH ways: the
/// generated class (`ScrapeTarget`, the issue's reproduction) and the `\$` spec
/// (`\$ScrapeTarget`, what a same-package consumer writes).
const _importedValueIntentFixtures =
    '''
$_annotationImport
import 'contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  ScrapeTarget get target;
  \$ScrapeTarget get specTarget;
  String get refreshKey;
}
''';

void main() {
  late PolymorphicIr ir;

  setUpAll(() async {
    ir = await _resolve({'intents.dart': _fixtures});
    expect(
      ir.diagnostics.map((d) => d.codeName),
      isEmpty,
      reason: 'the canonical fixture must resolve clean',
    );
  });

  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('#232 — intent fromWire round-trips', () {
    test('every leaf round-trips through fromWire(intent.toWire())', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final inspect = InspectProductIntent(productId: 'p-1');
  final delete = DeleteProductIntent(productId: 'p-2', reason: 'duplicate');

  final inspectBack = InspectProductIntent.fromWire(inspect.toWire());
  stdout.writeln('inspectOk=' + (inspectBack is BoundaryOk).toString());
  if (inspectBack is BoundaryOk<InspectProductIntent>) {
    final v = inspectBack.value;
    stdout.writeln('inspectProduct=' + v.productId);
    stdout.writeln('inspectName=' + v.intentName);
    stdout.writeln('inspectSafe=' + v.replaySafe.toString());
    stdout.writeln('inspectDigestSame=' +
        (v.intentDigest() == inspect.intentDigest()).toString());
  }

  final deleteBack = DeleteProductIntent.fromWire(delete.toWire());
  stdout.writeln('deleteOk=' + (deleteBack is BoundaryOk).toString());
  if (deleteBack is BoundaryOk<DeleteProductIntent>) {
    final v = deleteBack.value;
    stdout.writeln('deleteReason=' + v.reason);
    stdout.writeln('deleteName=' + v.intentName);
    stdout.writeln('deleteSafe=' + v.replaySafe.toString());
    stdout.writeln('deleteDigestSame=' +
        (v.intentDigest() == delete.intentDigest()).toString());
  }
''',
      );

      final lines = _lines(out);
      expect(lines['inspectOk'], 'true');
      expect(lines['inspectProduct'], 'p-1');
      // The declared identity name defaults to the generated CLASS name
      // (zorphy#844) — the value `runtimeType.toString()` produced before the
      // descriptor existed — while the polymorphic tag stays snake_case.
      expect(lines['inspectName'], 'InspectProductIntent');
      expect(lines['inspectSafe'], 'true', reason: 'leaf replaySafe preserved');
      expect(
        lines['inspectDigestSame'],
        'true',
        reason: 'digest stability across the wire round trip',
      );
      expect(lines['deleteOk'], 'true');
      expect(lines['deleteReason'], 'duplicate');
      expect(lines['deleteName'], 'DeleteProductIntent');
      expect(lines['deleteSafe'], 'false');
      expect(lines['deleteDigestSame'], 'true');
    });

    test('the sealed root dispatches on the discriminator', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final inspect = InspectProductIntent(productId: 'p-1');
  final delete = DeleteProductIntent(productId: 'p-3', reason: 'stale');

  final a = ProductIntent.fromWire(inspect.toWire());
  stdout.writeln('aType=' + (a is BoundaryOk<ProductIntent>
      ? a.value.runtimeType.toString() : a.toString()));
  if (a is BoundaryOk<ProductIntent>) {
    stdout.writeln('aSafe=' + a.value.replaySafe.toString());
    stdout.writeln('aDigestSame=' +
        (a.value.intentDigest() == inspect.intentDigest()).toString());
  }

  final b = ProductIntent.fromWire(delete.toWire());
  if (b is BoundaryOk<ProductIntent>) {
    stdout.writeln('bType=' + b.value.runtimeType.toString());
    stdout.writeln('bSafe=' + b.value.replaySafe.toString());
  }

  final missing = ProductIntent.fromWire({'productId': 'p-1'});
  stdout.writeln('missingErr=' + (missing is BoundaryErr).toString());
  if (missing is BoundaryErr<ProductIntent>) {
    stdout.writeln('missingPaths=' +
        missing.violations.map((v) => v.path).join(','));
  }

  final unknown = ProductIntent.fromWire({
    'kind': '__unknown_discriminator__',
    'productId': 'p-1',
  });
  stdout.writeln('unknownErr=' + (unknown is BoundaryErr).toString());
''',
      );

      final lines = _lines(out);
      expect(lines['aType'], 'InspectProductIntent');
      expect(lines['aSafe'], 'true', reason: 'per-leaf replay metadata');
      expect(lines['aDigestSame'], 'true');
      expect(lines['bType'], 'DeleteProductIntent');
      expect(lines['bSafe'], 'false');
      expect(lines['missingErr'], 'true', reason: 'missing discriminator');
      expect(lines['missingPaths'], '/kind');
      expect(lines['unknownErr'], 'true', reason: 'unknown discriminator');
    });

    test('nullable fields survive the round trip in both states', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final withNote = PingIntent(nonce: 'n-1', note: 'hi');
  final withoutNote = PingIntent(nonce: 'n-2');

  final back1 = PingIntent.fromWire(withNote.toWire());
  if (back1 is BoundaryOk<PingIntent>) {
    stdout.writeln('note=' + (back1.value.note ?? 'NULL'));
    stdout.writeln('digest1Same=' +
        (back1.value.intentDigest() == withNote.intentDigest()).toString());
  }
  final back2 = PingIntent.fromWire(withoutNote.toWire());
  if (back2 is BoundaryOk<PingIntent>) {
    stdout.writeln('absent=' + (back2.value.note ?? 'NULL'));
    stdout.writeln('digest2Same=' +
        (back2.value.intentDigest() == withoutNote.intentDigest()).toString());
  }
''',
      );

      final lines = _lines(out);
      expect(lines['note'], 'hi');
      expect(lines['digest1Same'], 'true');
      expect(lines['absent'], 'NULL');
      expect(lines['digest2Same'], 'true');
    });
  });

  group('#232 — <Intent>WireFixtures', () {
    test('validMap decodes; every corruptMaps entry is a BoundaryErr with '
        'exact paths', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  var validOk = 0;
  for (var seed = 0; seed < 4; seed++) {
    final wire = ProductIntentWireFixtures.validMap(seed: seed);
    final back = ProductIntent.fromWire(wire);
    if (back is BoundaryOk<ProductIntent>) validOk++;
  }
  stdout.writeln('validOk=' + validOk.toString());

  final paths = <String>[];
  var corruptOk = 0;
  for (final map in ProductIntentWireFixtures.corruptMaps()) {
    final back = ProductIntent.fromWire(map);
    if (back is BoundaryErr<ProductIntent>) {
      for (final v in back.violations) {
        paths.add(v.path);
      }
    } else {
      corruptOk++;
    }
  }
  stdout.writeln('corruptOk=' + corruptOk.toString());
  stdout.writeln('rootPaths=' + paths.toSet().join('|'));

  final leafPaths = <String>[];
  var leafErr = 0;
  for (final map in InspectProductIntentWireFixtures.corruptMaps()) {
    final back = InspectProductIntent.fromWire(map);
    if (back is BoundaryErr<InspectProductIntent>) leafErr++;
    for (final v in (back as BoundaryErr).violations) {
      leafPaths.add(v.path);
    }
  }
  stdout.writeln('leafErr=' + leafErr.toString());
  stdout.writeln('leafPaths=' + leafPaths.toSet().join('|'));

  final pingValid = PingIntent.fromWire(PingIntentWireFixtures.validMap());
  stdout.writeln('pingValidOk=' + (pingValid is BoundaryOk).toString());
  var pingErr = 0;
  for (final map in PingIntentWireFixtures.corruptMaps()) {
    if (PingIntent.fromWire(map) is BoundaryErr) pingErr++;
  }
  stdout.writeln('pingErr=' + pingErr.toString());
''',
      );

      final lines = _lines(out);
      expect(
        lines['validOk'],
        '4',
        reason: 'every seed of validMap decodes clean through the rotation',
      );
      expect(
        lines['corruptOk'],
        '0',
        reason: 'the gate: 100% of corruptMaps return BoundaryErr',
      );
      expect(
        lines['rootPaths'],
        contains('/kind'),
        reason: 'missing/unknown discriminator report the exact tag path',
      );
      expect(
        lines['rootPaths'],
        contains('/productId'),
        reason: 'required-field corruption reports the exact field path',
      );
      expect(
        lines['rootPaths'],
        contains('/reason'),
        reason: 'every leaf payload is covered by the root fixtures',
      );
      expect(lines['leafErr'], isNot('0'));
      expect(lines['pingValidOk'], 'true');
      expect(lines['pingErr'], isNot('0'));
    });
  });

  group('#232 — <Intent>MockData', () {
    test('seeded lists rotate deterministically across all subtypes', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final list = ProductIntentMockData.list(count: 6);
  stdout.writeln('len=' + list.length.toString());
  stdout.writeln('types=' +
      list.map((i) => i.runtimeType.toString()).join(','));
  stdout.writeln('names=' + list.map((i) => i.intentName).join(','));

  final again = ProductIntentMockData.list(count: 6);
  var same = list.length == again.length;
  for (var i = 0; i < list.length && same; i++) {
    same = list[i].intentDigest() == again[i].intentDigest();
  }
  stdout.writeln('deterministic=' + same.toString());

  final single = ProductIntentMockData.single(seed: 1);
  stdout.writeln('singleType=' + single.runtimeType.toString());

  final pings = PingIntentMockData.list(count: 3);
  stdout.writeln('pingSeed=' + pings.first.nonce);

  final pingsAgain = PingIntentMockData.list(count: 3);
  stdout.writeln('pingDeterministic=' +
      (pings.first.intentDigest() == pingsAgain.first.intentDigest())
          .toString());
''',
      );

      final lines = _lines(out);
      expect(lines['len'], '6');
      expect(
        lines['types'],
        'InspectProductIntent,DeleteProductIntent,InspectProductIntent,'
        'DeleteProductIntent,InspectProductIntent,DeleteProductIntent',
        reason: 'seed % leaves rotates across every concrete leaf',
      );
      expect(lines['deterministic'], 'true');
      expect(lines['singleType'], 'DeleteProductIntent');
      expect(lines['pingSeed'], startsWith('nonce-'));
      expect(lines['pingDeterministic'], 'true');
    });

    test('MockData seeds feed the wire fixtures consistently', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final seeded = ProductIntentMockData.single(seed: 0);
  final wire = ProductIntentWireFixtures.validMap(seed: 0);
  final back = ProductIntent.fromWire(wire);
  var same = back is BoundaryOk<ProductIntent>;
  if (back is BoundaryOk<ProductIntent>) {
    same = back.value.intentDigest() == seeded.intentDigest();
  }
  stdout.writeln('fixtureMatchesMock=' + same.toString());
''',
      );

      expect(_lines(out)['fixtureMatchesMock'], 'true');
    });
  });

  group('#232 — intent-valued nested fields decode through the codec', () {
    test('an entity field typed as an intent round-trips decoded', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final inspect = InspectProductIntent(productId: 'p-9');
  final checkout = Checkout.fromTrusted(id: 'c-1', pending: inspect);

  final wire = checkout.toWire();
  stdout.writeln('pendingIsMap=' + (wire['pending'] is Map).toString());

  final back = Checkout.fromWire(wire);
  stdout.writeln('checkoutOk=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<Checkout>) {
    final pending = back.value.pending;
    stdout.writeln('pendingType=' +
        (pending is InspectProductIntent ? 'decoded' : 'other'));
    if (pending is InspectProductIntent) {
      stdout.writeln('pendingProduct=' + pending.productId);
      stdout.writeln('pendingDigestSame=' +
          (pending.intentDigest() == inspect.intentDigest()).toString());
    }
  }

  // A corrupt nested intent yields a BoundaryErr re-pathed under the field.
  final corruptWire = Map<String, Object?>.of(checkout.toWire())
    ..['pending'] = 'not-an-intent';
  final corrupt = Checkout.fromWire(corruptWire);
  stdout.writeln('corruptErr=' + (corrupt is BoundaryErr).toString());
''',
      );

      final lines = _lines(out);
      expect(
        lines['pendingIsMap'],
        'true',
        reason: 'toWire encodes the intent through its own toWire',
      );
      expect(lines['checkoutOk'], 'true');
      expect(
        lines['pendingType'],
        'decoded',
        reason: 'fromWire decodes the nested intent, not a raw wire value',
      );
      expect(lines['pendingProduct'], 'p-9');
      expect(lines['pendingDigestSame'], 'true');
      expect(lines['corruptErr'], 'true');
    });
  });

  group('#242 — review findings', () {
    test('a standalone numeric intent gets its value-exact helper', () async {
      // The composed program must COMPILE: with helper selection using the
      // entity/value (widening) config for every node, a `num`-only intent
      // referenced `_boundaryAs<num>` without the helper being emitted. A
      // DEDICATED fixture (no scalar fields) isolates that selection — the
      // shared fixture's `String` fields would emit `_boundaryAs` anyway.
      final numericSource =
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$AmountIntent {
  num get amount;
}
''';
      final numericIr = await _resolve({'intents.dart': numericSource});
      final out = await _runComposed(
        numericIr,
        {'intents.dart': numericSource},
        '''
  final amount = AmountIntent(amount: 2);
  final back = AmountIntent.fromWire(amount.toWire());
  stdout.writeln('ok=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<AmountIntent>) {
    stdout.writeln('amount=' + back.value.amount.toString());
    stdout.writeln('intExact=' + (back.value.amount is int).toString());
    stdout.writeln('digestSame=' +
        (back.value.intentDigest() == amount.intentDigest()).toString());
  }
''',
      );

      final lines = _lines(out);
      expect(lines['ok'], 'true');
      expect(lines['amount'], '2');
      expect(
        lines['intExact'],
        'true',
        reason: 'widenNumbers:false keeps the int 2 distinct from 2.0',
      );
      expect(lines['digestSame'], 'true');
    });

    test('nullable list/map elements survive the round trip', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final value = NullableCollectionsIntent(
    items: ['a', null, 'c'],
    labels: {'k': null, 'v': 'x'},
  );
  final back = NullableCollectionsIntent.fromWire(value.toWire());
  stdout.writeln('ok=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<NullableCollectionsIntent>) {
    stdout.writeln('items=' + back.value.items.toString());
    stdout.writeln('labels=' + back.value.labels.toString());
    stdout.writeln('digestSame=' +
        (back.value.intentDigest() == value.intentDigest()).toString());
  }
''',
      );

      final lines = _lines(out);
      expect(lines['ok'], 'true');
      expect(lines['items'], '[a, null, c]');
      expect(lines['labels'], '{k: null, v: x}');
      expect(lines['digestSame'], 'true');
    });
  });

  group('#313 — review findings: enum fields on the intent surface', () {
    // The intent codec used to build BoundaryField WITHOUT `isEnum` /
    // `enumElementTypes`, and its toWire + intentDigest read raw fields. A
    // collection of enums (the reachable case — a bare enum field is refused
    // by E004) therefore reproduced Gap-1: wire names were TYPE violations,
    // jsonEncode(toWire()) threw, and digest threw on the Enum instance.
    // The IR already carries both flags.
    const enumSource =
        '''
$_annotationImport
part 'intents.zorphy.dart';

enum AccountTier { free, pro, enterprise }

@ZorphyIntent(replaySafe: true)
abstract class \$TierIntent {
  // A bare enum field is rejected by ZORPHY_E004's canonical-JSON gate; a
  // collection OF enums is the reachable intent path for the same Gap-1 bug.
  List<AccountTier> get tiers;
  Map<String, AccountTier> get labels;
  List<AccountTier>? get optionalTiers;
}
''';

    test('toWire writes enum names and fromWire resolves them back', () async {
      final enumIr = await _resolve({'intents.dart': enumSource});
      expect(
        enumIr.diagnostics.map((d) => d.codeName),
        isEmpty,
        reason: 'the enum fixture must resolve clean',
      );
      final out = await _runComposed(
        enumIr,
        {'intents.dart': enumSource},
        '''
  final intent = TierIntent(
    tiers: [AccountTier.free, AccountTier.enterprise],
    labels: {'primary': AccountTier.pro},
    optionalTiers: [AccountTier.free],
  );
  final wire = intent.toWire();
  stdout.writeln('tiers=' + wire['tiers'].toString());
  stdout.writeln('labels=' + wire['labels'].toString());
  stdout.writeln('optional=' + wire['optionalTiers'].toString());
  stdout.writeln('json=' + jsonEncode(wire));
  final back = TierIntent.fromWire(wire);
  stdout.writeln('ok=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<TierIntent>) {
    stdout.writeln('tiersBack=' + back.value.tiers.toString());
    stdout.writeln('labelsBack=' + back.value.labels.toString());
    stdout.writeln('optionalBack=' + back.value.optionalTiers.toString());
    stdout.writeln('digestSame=' +
        (back.value.intentDigest() == intent.intentDigest()).toString());
  }

  final nullIntent = TierIntent(
    tiers: [], labels: {}, optionalTiers: null,
  );
  final nullBack = TierIntent.fromWire(nullIntent.toWire());
  stdout.writeln('nullOk=' + (nullBack is BoundaryOk).toString());
  if (nullBack is BoundaryOk<TierIntent>) {
    stdout.writeln('nullBack=' +
        (nullBack.value.optionalTiers == null ? 'NULL' : 'NOT_NULL'));
    stdout.writeln('nullDigestSame=' +
        (nullBack.value.intentDigest() == nullIntent.intentDigest())
            .toString());
  }
''',
        // The part-file fragment has no directives; the composed program is
        // self-contained, so the enum the source resolved must be re-declared
        // here for the generated code to compile.
        preamble: 'enum AccountTier { free, pro, enterprise }',
      );

      final lines = _lines(out);
      expect(lines['tiers'], '[free, enterprise]');
      expect(lines['labels'], '{primary: pro}');
      expect(lines['optional'], '[free]');
      expect(
        lines['json'],
        contains('"tiers":["free","enterprise"]'),
        reason: 'jsonEncode(toWire()) survives for enum elements',
      );
      expect(lines['ok'], 'true', reason: 'fromWire resolves enum names');
      expect(lines['tiersBack'], '[AccountTier.free, AccountTier.enterprise]');
      expect(lines['labelsBack'], '{primary: AccountTier.pro}');
      expect(lines['optionalBack'], '[AccountTier.free]');
      expect(lines['digestSame'], 'true');
      expect(lines['nullOk'], 'true');
      expect(lines['nullBack'], 'NULL');
      expect(lines['nullDigestSame'], 'true');
    });
  });

  group('#600 — ZorphyPatch/@ZorphyValue command payloads', () {
    test(
      'an intent carrying ZorphyPatch<Product> round-trips and replays',
      () async {
        final commandIr = await _resolve({'intents.dart': _commandFixtures});
        expect(
          commandIr.diagnostics.map((d) => d.codeName),
          isEmpty,
          reason: 'the #600 command fixture must resolve clean',
        );
        final out = await _runComposed(
          commandIr,
          {'intents.dart': _commandFixtures},
          '''
  final base = Product.fromTrusted(id: 'p-1', name: 'Widget');
  final patch = ProductPatch.diff(base, base.copyWith(name: 'Gadget'));
  final add = AddProduct(
    patch: patch,
    data: CommandData.fromTrusted(note: 'restock'),
    at: DateTime.utc(2026, 1, 2),
  );

  // Acceptance 1: toWire -> fromWire round-trips the patch envelope.
  final back = AddProduct.fromWire(add.toWire());
  stdout.writeln('roundTripOk=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<AddProduct>) {
    final applied = back.value.patch.apply(base);
    stdout.writeln('patchApplied=' + applied.name);
    stdout.writeln('dataNote=' + back.value.data.note);
    stdout.writeln('digestSame=' +
        (back.value.intentDigest() == add.intentDigest()).toString());
  }

  // Acceptance 2: a ZfaSyncOutbox enqueue/replay cycle is a JSON hop of the
  // wire map (the WAL journal) — jsonEncode then jsonDecode then fromWire.
  final journal = jsonEncode(add.toWire());
  final replayed = AddProduct.fromWire(
      jsonDecode(journal) as Map<String, Object?>);
  stdout.writeln('outboxOk=' + (replayed is BoundaryOk).toString());
  if (replayed is BoundaryOk<AddProduct>) {
    stdout.writeln('outboxApplied=' +
        replayed.value.patch.apply(base).name);
  }
''',
        );

        final lines = _lines(out);
        expect(
          lines['roundTripOk'],
          'true',
          reason: 'toWire/fromWire round-trip',
        );
        expect(
          lines['patchApplied'],
          'Gadget',
          reason: 'patch survives the wire',
        );
        expect(
          lines['dataNote'],
          'restock',
          reason: '@ZorphyValue DTO survives',
        );
        expect(
          lines['digestSame'],
          'true',
          reason: 'digest stable across round trip',
        );
        expect(lines['outboxOk'], 'true', reason: 'outbox replay decodes');
        expect(
          lines['outboxApplied'],
          'Gadget',
          reason: 'patch survives outbox replay',
        );
      },
    );

    test('an imported @ZorphyValue round-trips as an intent field', () async {
      final importedIr = await _resolve({
        'contract.dart': _importedContractSource,
        'intents.dart': _importedValueIntentFixtures,
      });
      expect(
        importedIr.diagnostics.map((d) => d.codeName),
        isEmpty,
        reason: 'the imported value carries a generated wire contract',
      );
      final out = await _runComposed(
        importedIr,
        {
          'contract.dart': _importedContractSource,
          'intents.dart': _importedValueIntentFixtures,
        },
        '''
  final intent = ScrapePageIntent(
    target: ScrapeTarget(host: 'a.example', port: 80),
    specTarget: ScrapeTarget(host: 'b.example', port: 443),
    refreshKey: 'r-1',
  );

  final back = ScrapePageIntent.fromWire(intent.toWire());
  stdout.writeln('roundTripOk=' + (back is BoundaryOk).toString());
  if (back is BoundaryOk<ScrapePageIntent>) {
    stdout.writeln('target=' +
        back.value.target.host + ':' + back.value.target.port.toString());
    stdout.writeln('specTarget=' +
        back.value.specTarget.host + ':' +
        back.value.specTarget.port.toString());
    stdout.writeln('digestSame=' +
        (back.value.intentDigest() == intent.intentDigest()).toString());
  }

  // The outbox journal is a JSON hop: a raw instance would throw here.
  final journal = jsonEncode(intent.toWire());
  final replayed = ScrapePageIntent.fromWire(
      jsonDecode(journal) as Map<String, Object?>);
  stdout.writeln('outboxOk=' + (replayed is BoundaryOk).toString());

  final corrupt = ScrapePageIntent.fromWire(<String, Object?>{
    ...intent.toWire(),
    'target': <String, Object?>{'host': 7, 'port': 'eighty'},
  });
  stdout.writeln('corruptErr=' + (corrupt is BoundaryErr).toString());
  if (corrupt is BoundaryErr<ScrapePageIntent>) {
    stdout.writeln('corruptPaths=' +
        corrupt.violations.map((v) => v.path).join(','));
  }
''',
        preamble: "import 'contract.dart';",
      );

      final lines = _lines(out);
      expect(lines['roundTripOk'], 'true');
      expect(lines['target'], 'a.example:80');
      expect(lines['specTarget'], 'b.example:443');
      expect(lines['digestSame'], 'true');
      expect(lines['outboxOk'], 'true');
      expect(lines['corruptErr'], 'true');
      expect(lines['corruptPaths'], contains('/target/host'));
    });
  });
}
