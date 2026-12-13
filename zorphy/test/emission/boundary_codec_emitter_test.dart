// Tests for arrrrny/zorphy#956: an intent's `toWire()` is refused by its own
// `fromWire(mode: ZorphyWireMode.strict)`.
//
// The intent surface always stamps its discriminator (`kind: <tag>`) on encode
// (IntentEmitter), but the boundary codec's strict-mode unknown-key check only
// admitted the discriminator for a node with `superTypes` — so a STANDALONE
// intent rejected its own wire in strict mode while a hierarchy leaf passed.
//
// Runtime tests in the #232 style: the composed fragment (the production
// `ArchetypeComposer` output) is written into a temp package, compiled and
// EXECUTED, and the acceptance criteria are asserted against the running
// generated code:
//   - every generated intent archetype round-trips in strict mode;
//   - strict mode still rejects a genuinely unknown key (the trust boundary is
//     not weakened);
//   - a polymorphic root still dispatches on the discriminator in strict mode.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.boundary_codec_tmp');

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
Future<String> _runComposed(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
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

/// A sealed intent root with two leaves and a STANDALONE intent (no
/// hierarchy): the standalone is the shape #956 reported.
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
''';

Map<String, String> _lines(String out) => {
  for (final line in out.split('\n'))
    if (line.contains('='))
      line.substring(0, line.indexOf('=')): line.substring(
        line.indexOf('=') + 1,
      ),
};

void main() {
  late PolymorphicIr ir;

  setUpAll(() async {
    ir = await _resolve({'intents.dart': _fixtures});
    expect(
      ir.diagnostics.map((d) => d.codeName),
      isEmpty,
      reason: 'the intent fixture must resolve clean',
    );
  });

  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('#956 — strict mode accepts the archetype\'s own discriminator', () {
    test('every intent archetype round-trips in strict mode', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  void check(String name, Object result) {
    if (result is BoundaryErr) {
      stdout.writeln(name + '=err:' +
          result.violations.map((v) => v.path).join(','));
    } else {
      stdout.writeln(name + '=ok');
    }
  }

  // A hierarchy leaf.
  check('InspectProductIntent', InspectProductIntent.fromWire(
      InspectProductIntent(productId: 'p-1').toWire(),
      mode: ZorphyWireMode.strict));
  check('DeleteProductIntent', DeleteProductIntent.fromWire(
      DeleteProductIntent(productId: 'p-2', reason: 'duplicate').toWire(),
      mode: ZorphyWireMode.strict));
  // A standalone intent: no superTypes, yet toWire still stamps `kind`.
  final pingWire = PingIntent(nonce: 'n-1', note: 'hi').toWire();
  stdout.writeln('PingIntent.hasKind=' + pingWire.containsKey('kind').toString());
  check('PingIntent', PingIntent.fromWire(pingWire, mode: ZorphyWireMode.strict));
  // The polymorphic root.
  check('ProductIntent', ProductIntent.fromWire(
      InspectProductIntent(productId: 'p-3').toWire(),
      mode: ZorphyWireMode.strict));
''',
      );

      final lines = _lines(out);
      expect(lines['InspectProductIntent'], 'ok');
      expect(lines['DeleteProductIntent'], 'ok');
      expect(
        lines['PingIntent.hasKind'],
        'true',
        reason:
            'the standalone intent wire must actually carry its '
            'discriminator, or strict acceptance proves nothing',
      );
      expect(
        lines['PingIntent'],
        'ok',
        reason: 'a standalone intent must accept its own stamped discriminator',
      );
      expect(lines['ProductIntent'], 'ok');
    });

    test('strict mode still rejects a genuinely unknown key', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final ping = PingIntent(nonce: 'n-2');
  final bogus = Map<String, Object?>.of(ping.toWire())..['bogus'] = 1;
  final bad = PingIntent.fromWire(bogus, mode: ZorphyWireMode.strict);
  if (bad is BoundaryErr<PingIntent>) {
    stdout.writeln('bogus=' + bad.violations.map((v) => v.path).join(','));
  } else {
    stdout.writeln('bogus=ok');
  }
''',
      );

      expect(
        _lines(out)['bogus'],
        '/bogus',
        reason: 'the fix must not weaken the strict trust boundary',
      );
    });

    test('the polymorphic root still dispatches in strict mode', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final wire = DeleteProductIntent(productId: 'p-9', reason: 'stale').toWire();
  final back = ProductIntent.fromWire(wire, mode: ZorphyWireMode.strict);
  stdout.writeln('type=' + (back is BoundaryOk<ProductIntent>
      ? back.value.runtimeType.toString()
      : 'err'));
  stdout.writeln('reason=' + (back is BoundaryOk<ProductIntent>
      ? (back.value as DeleteProductIntent).reason
      : '-'));
''',
      );

      final lines = _lines(out);
      expect(lines['type'], 'DeleteProductIntent');
      expect(lines['reason'], 'stale');
    });
  });

  group('#1032 review — nested Set round-trip, bool/Uri ordering', () {
    const fixtures =
        '''
$_annotationImport
part 'sets.zorphy.dart';

@ZorphyValue()
abstract class \$Bag {
  List<Set<String>> get groups;
  List<Set<String>?> get maybeGroups;
  Set<bool> get flags;
  Set<Uri> get links;
  Set<ZorphyWireMode> get tiers;
  List<Set<ZorphyWireMode>> get tierGroups;
}
''';

    test('nested Set elements round-trip and bool/Uri stay safe', () async {
      final setIr = await _resolve({'intents.dart': fixtures});
      expect(
        setIr.diagnostics.map((d) => d.codeName),
        isEmpty,
        reason: 'the Set fixture must resolve clean',
      );
      final out = await _runComposed(
        setIr,
        {'intents.dart': fixtures},
        '''
  final bag = Bag.fromTrusted(
    groups: [{'a', 'b'}, <String>{}],
    maybeGroups: [{'x'}, null],
    flags: {true, false},
    links: {Uri.parse('https://b.example'), Uri.parse('https://a.example')},
    tiers: {ZorphyWireMode.strict, ZorphyWireMode.tolerant},
    tierGroups: [<ZorphyWireMode>{ZorphyWireMode.strict}],
  );
  final back = Bag.fromWire(bag.toWire());
  if (back is BoundaryOk<Bag>) {
    final v = back.value;
    stdout.writeln('groups=' + (v.groups.map((s) => s.join('|')).join(';')));
    stdout.writeln('maybe=' +
        v.maybeGroups.map((s) => s == null ? 'null' : s.join('|')).join(';'));
    stdout.writeln('flags=' + v.flags.length.toString());
    stdout.writeln('links=' + v.links.length.toString());
    stdout.writeln('tiers=' + (v.tiers.map((t) => t.name).toList()..sort()).join(','));
    stdout.writeln('tierGroups=' +
        v.tierGroups.map((s) => s.map((t) => t.name).join('|')).join(';'));
  } else {
    stdout.writeln('err=' +
        (back as BoundaryErr<Bag>).violations.map((v) => v.path).join(','));
  }
  final a = Bag.fromTrusted(
    groups: [], maybeGroups: [], flags: {true, false}, links: {},
    tiers: {}, tierGroups: [],
  ).toWire();
  final b = Bag.fromTrusted(
    groups: [], maybeGroups: [], flags: {false, true}, links: {},
    tiers: {}, tierGroups: [],
  ).toWire();
  stdout.writeln('boolOrder=' + (a['flags'].toString() == b['flags'].toString()).toString());
  stdout.writeln('uriWire=' + (a['links'] is List).toString());
''',
      );

      final lines = _lines(out);
      expect(lines['err'], isNull);
      expect(lines['groups'], 'a|b;');
      expect(lines['maybe'], 'x;null');
      expect(lines['flags'], '2');
      expect(lines['links'], '2');
      expect(lines['tiers'], 'strict,tolerant');
      expect(lines['tierGroups'], 'strict');
      expect(
        lines['boolOrder'],
        'true',
        reason: 'a bool Set has no Comparable order; it needs a comparator',
      );
      expect(
        lines['uriWire'],
        'true',
        reason: 'Uri is not Comparable: sorting it would throw in toWire()',
      );
    });
  });

  group('#1039 — a generic T carrying a collection encodes', () {
    const fixtures =
        '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyUnion()
abstract class \$AsyncSlice<T> {
  factory \$AsyncSlice.ready({required T data}) = \$AsyncSliceReady<T>;
}

@ZorphyValue()
class \$AsyncSliceReady<T> implements \$AsyncSlice<T> {
  @override
  final T data;
  const \$AsyncSliceReady({required this.data});
}

@ZorphyValue()
class \$Item {
  final String sku;
  const \$Item({required this.sku});
}
''';

    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve({'intents.dart': fixtures});
    });

    test('List, Set, Map and List<archetype> payloads encode', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': fixtures},
        '''
  String show(Object? Function() f) {
    try {
      return f().toString();
    } catch (e) {
      return 'threw:' + e.runtimeType.toString();
    }
  }
  stdout.writeln('list=' +
      show(() => AsyncSliceReady<List<int>>(data: [1, 2]).toWire()));
  stdout.writeln('nested=' +
      show(() => AsyncSliceReady<List<List<String>>>(
          data: [['a'], []]).toWire()));
  stdout.writeln('set=' +
      show(() => AsyncSliceReady<Set<String>>(data: {'b', 'a'}).toWire()));
  stdout.writeln('map=' +
      show(() => AsyncSliceReady<Map<String, int>>(data: {'a': 1}).toWire()));
  stdout.writeln('items=' +
      show(() => AsyncSliceReady<List<Item>>(
          data: [Item(sku: 's-1')]).toWire()));
  stdout.writeln('failClosed=' +
      show(() => AsyncSliceReady<List<Object>>(data: [Object()]).toWire()));
  stdout.writeln('badKey=' +
      show(() => AsyncSliceReady<Map<int, int>>(data: {1: 2}).toWire()));
''',
      );

      final lines = _lines(out);
      expect(lines['list'], contains('data: [1, 2]'));
      expect(lines['nested'], contains('data: [[a], []]'));
      expect(lines['set'], contains('data: [b, a]'));
      expect(lines['map'], contains('data: {a: 1}'));
      expect(
        lines['items'],
        contains('data: [{sku: s-1}]'),
        reason: 'an archetype element encodes through its own toWire()',
      );
      expect(
        lines['failClosed'],
        'threw:ArgumentError',
        reason: 'an unencodable element is still a programming error',
      );
      expect(
        lines['badKey'],
        'threw:ArgumentError',
        reason: 'a wire map is String-keyed; jsonEncode rejects other keys',
      );
    });
  });

  group('#1085 review — a Set<T> element honors the caller\'s encoder', () {
    const fixtures =
        '''
$_annotationImport
part 'sets.zorphy.dart';

@ZorphyValue()
abstract class \$Sack<T> {
  Set<T> get items;
  List<T> get listed;
}
''';

    test('Set<T> encodes through encodeT exactly as List<T> does', () async {
      final sackIr = await _resolve({'intents.dart': fixtures});
      expect(
        sackIr.diagnostics.map((d) => d.codeName),
        isEmpty,
        reason: 'the generic Set fixture must resolve clean',
      );
      final out = await _runComposed(
        sackIr,
        {'intents.dart': fixtures},
        '''
  Map<String, Object?> encodeInt(int value, {int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'n': value + 100};
  final sack = Sack<int>.fromTrusted(items: {1, 2}, listed: [1, 2]);
  final wire = sack.toWire(encodeT: encodeInt);
  stdout.writeln('set=' + (wire['items'] as List).join(','));
  stdout.writeln('list=' + (wire['listed'] as List).join(','));
''',
      );

      final lines = _lines(out);
      expect(lines['list'], '{n: 101},{n: 102}');
      expect(
        lines['set'],
        lines['list'],
        reason:
            'a Set<T> element is a type parameter like a List<T> element: '
            'without the encoder it falls back to the runtime guard and the '
            'two collections encode the same T differently',
      );
    });
  });

  group('#1085 review — a withheld variant does not round-trip', () {
    const fixtures =
        '''
$_annotationImport
part 'bounds.zorphy.dart';

@ZorphyUnion()
abstract class \$Measure<T extends num> {
  T get amount;
}

@ZorphyValue()
abstract class \$Narrow<T extends int> implements \$Measure<T> {}

@ZorphyValue()
abstract class \$Wide<T extends num> implements \$Measure<T> {}
''';

    test('Narrow held as Measure<num> encodes a tag fromWire rejects', () async {
      final measureIr = await _resolve({'intents.dart': fixtures});
      expect(
        measureIr.diagnostics.map((d) => d.codeName),
        isEmpty,
        reason: 'the tight-bound fixture must resolve clean',
      );
      final out = await _runComposed(
        measureIr,
        {'intents.dart': fixtures},
        '''
  ZorphyBoundaryResult<num> decodeNum(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => BoundaryOk<num>(raw['amount'] as num);
  final Measure<num> measured = Narrow<int>.fromTrusted(amount: 5);
  final wire = measured.toWire();
  stdout.writeln('tag=' + wire['kind'].toString());
  final back = Measure.fromWire<num>(wire, decodeNum);
  stdout.writeln('back=' +
      (back is BoundaryErr<Measure<num>>
          ? back.violations.map((v) => v.path).join(',')
          : 'ok'));
''',
      );

      final lines = _lines(out);
      expect(
        lines['tag'],
        'narrow',
        reason: 'the value encodes the tag of its concrete arm',
      );
      expect(
        lines['back'],
        '/kind',
        reason:
            'the Narrow arm is withheld at Measure<num>, so the tag the value '
            'encoded is rejected on decode: the pair round-trips as neither',
      );
    });
  });

  group('#1095 — a leaf validates its own discriminator', () {
    test('a leaf rejects a sibling tag and a missing tag', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final wire = DeleteProductIntent(productId: 'p-1', reason: 'x').toWire();
  String probe(Object? result) {
    if (result is BoundaryErr<DeleteProductIntent>) {
      return result.violations.map((v) => v.path).join(',');
    }
    return 'ok';
  }
  stdout.writeln('own=' + probe(DeleteProductIntent.fromWire(wire)));
  stdout.writeln('sibling=' + probe(DeleteProductIntent.fromWire(
      Map<String, Object?>.of(wire)..['kind'] = 'inspect_product_intent')));
  stdout.writeln('missing=' + probe(DeleteProductIntent.fromWire(
      Map<String, Object?>.of(wire)..remove('kind'))));
''',
      );

      final lines = _lines(out);
      expect(lines['own'], 'ok', reason: 'the leaf accepts its own wire');
      expect(
        lines['sibling'],
        '/kind',
        reason:
            'a payload tagged as a sibling variant must not decode into this '
            'leaf',
      );
      expect(
        lines['missing'],
        '/kind',
        reason:
            'toWire always stamps the tag, so an untagged payload is not '
            'this leaf',
      );
    });

    test('a standalone intent rejects a foreign tag and a missing tag', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final wire = PingIntent(nonce: 'n-1').toWire();
  String probe(Object? result) {
    if (result is BoundaryErr<PingIntent>) {
      return result.violations.map((v) => v.path).join(',');
    }
    return 'ok';
  }
  stdout.writeln('own=' + probe(PingIntent.fromWire(wire)));
  stdout.writeln('foreign=' + probe(PingIntent.fromWire(
      Map<String, Object?>.of(wire)..['kind'] = 'inspect_product_intent')));
  stdout.writeln('missing=' + probe(PingIntent.fromWire(
      Map<String, Object?>.of(wire)..remove('kind'))));
''',
      );

      final lines = _lines(out);
      expect(lines['own'], 'ok', reason: 'the intent accepts its own wire');
      expect(
        lines['foreign'],
        '/kind',
        reason:
            'toWire stamps the tag on every intent, standalone included, so a '
            'payload tagged as another command must not decode into this one',
      );
      expect(
        lines['missing'],
        '/kind',
        reason:
            'toWire always stamps the tag, so an untagged payload is not '
            'this intent',
      );
    });
  });
}
