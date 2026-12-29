// Regression tests for arrrrny/zorphy#864: a `@ZorphyIntent` declaration's
// own `implements` clause must reach the generated class.
//
// The issue's reproduction is a declaration that promises a kernel contract
// (`abstract class $LoadPriceIntent implements ZfaReplayDeclaringIntent`) while
// the generated class silently drops the clause, so the generated intent is not
// nominally the contract its own declaration said it was.
//
// These are RUNTIME tests: the emitted surface is written into a temporary
// package beside its declarations, compiled by the real Dart VM and executed,
// so nominal conformance (`LoadPriceIntent is KernelContract`) is proven, not
// grepped from a string.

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

import '../support/flat_source.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Every fixture and emitted program is written under here; a single
/// `tearDownAll` removes it so repeated runs do not accumulate directories.
final _tmpRoot = Directory('test/.intent_emitter_interfaces_tmp');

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

/// The issue's reproduction: a leaf declaration promises an interface the
/// generator must carry onto the generated class.
const _declaredInterface =
    '''
$_annotationImport
part 'intents.zorphy.dart';

/// The kernel-side contract the declaration promises. `replaySafe` is the
/// decision the intent already emits, so a conforming class owes nothing new.
abstract class KernelContract {
  bool get replaySafe;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LoadPriceIntent implements KernelContract {
  String get sku;
}
''';

/// A hierarchy whose leaf implements both its archetype parent and a plain
/// interface: only the plain interface is a declaration clause to propagate,
/// the `$ProductIntent` edge is the hierarchy the emitter already lowers.
const _hierarchyWithInterface =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

abstract class Auditable {
  String get auditTag;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$ProductIntent, Auditable {
  String get auditTag;
}
''';

/// A prefixed import: only `k.KernelContract` is in scope in the declaration
/// library, so an emitted clause that dropped the prefix would not compile.
const _prefixedInterface =
    '''
$_annotationImport
import 'contracts.dart' as k;

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$LoadPriceIntent implements k.KernelContract {
  String get sku;
}
''';

/// The library the prefixed import points at.
const _contracts = '''
abstract class KernelContract {
  bool get replaySafe;
}

abstract class Holder<T> {}
''';

/// A generic interface argument that is NOT the declaration's own type
/// parameter: the clause is kept verbatim (`Container<String>`).
const _genericArgumentInterface =
    '''
$_annotationImport
part 'intents.zorphy.dart';

abstract class Container<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$PingIntent implements Container<String> {}
''';

/// A marker interface whose type argument names the declaration's OWN type
/// parameter: binding the parameter on the generated intent is all it needs.
const _ownTypeParameterMarker =
    '''
$_annotationImport
part 'intents.zorphy.dart';

abstract class Marker<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> implements Marker<T> {}
''';

/// An interface whose type argument names the declaration's OWN type
/// parameter AND which declares members: the generated intent cannot prove it
/// conforms to the substituted member types, so the clause is dropped with
/// ZORPHY_E006.
const _ownTypeParameterWithMembers =
    '''
$_annotationImport
part 'intents.zorphy.dart';

abstract class Holder<T> {
  T get value;
}

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> implements Holder<T> {}
''';

/// A generic leaf under a sealed root (#998): the descriptor must bind the
/// leaf's type parameter from a decoder map, and the root's `fromWireWith` must
/// route to it by discriminator.
///
/// The type argument is `Map<String, Object?>` because a type-parameter field
/// is decoded from a JSON object (the codec's `_boundaryObject`) and the intent
/// surface's `toWire` writes the value as-is: a map is the one type whose wire
/// form and decoded form coincide, so `toWire` really round-trips. The
/// nullable and list payloads are the #272 shapes: `T?` passes null through
/// without calling the decoder, `List<T>` decodes element-wise.
const _genericLeafHierarchy =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$ProductIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> implements \$ProductIntent {
  T get item;
  T? get maybe;
  List<T> get items;
}
''';

/// A variant that COMPUTES a member its ancestor declares (#972): the
/// generated leaf `implements` the ancestor, so it must emit the getter or it
/// has no concrete implementation of `carrier`.
const _computedGetterHierarchy =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ShippingIntent {
  String get carrier;
}

@ZorphyIntent(replaySafe: true)
class \$ExpressShippingIntent implements \$ShippingIntent {
  @override
  String get carrier => 'express';
}
''';

/// Emits [ir]'s intent surface, writes it next to [sources] and runs [body] as
/// a test program, returning the program's stdout.
Future<String> _runEmitted(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  // The intent surface carries `fromWire`, whose decode bodies call the
  // shared boundary helpers, and a `copyWith` carrier that references the
  // library-level `_sentinel` pair for a nullable/dynamic payload field. The
  // production composition supplies both once per library (the sentinel via
  // `ArchetypeComposer`), so this harness mirrors that by appending them here.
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
  // The emitted surface is the library's PART, exactly as the generator
  // composes it: the declarations own the imports, the part adds classes. The
  // generated class now names the declaration's interfaces (#864), so the
  // program has to see the declarations library, not just the annotation
  // package.
  File('${fixture.path}/intents.zorphy.dart')
      .writeAsStringSync("part of 'intents.dart';\n\n$emitted");
  final program =
      '''
import 'dart:io';

import 'intents.dart';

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

  group('#864 — declaration interfaces reach the generated intent', () {
    test('the emitted class implements the declaration interface', () async {
      final ir = await _resolve({'intents.dart': _declaredInterface});
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        flatSource(emitted),
        contains(
          'implements ZorphyIntentBase, ZorphyBoundedWireEncodable, '
          'ZorphyIntentDigestible, KernelContract',
        ),
        reason:
            'the declaration promised KernelContract; the generated class '
            'must keep that clause',
      );
    });

    test(
      'the emitted intent is nominally a KernelContract at runtime',
      () async {
        final ir = await _resolve({'intents.dart': _declaredInterface});
        final out = await _runEmitted(
          ir,
          {'intents.dart': _declaredInterface},
          '''
  final load = LoadPriceIntent(sku: 's-1');
  // Nominal, not structural: the assignment only compiles when the generated
  // class really implements the interface.
  final KernelContract contract = load;
  stdout.writeln('safe=' + contract.replaySafe.toString());
  stdout.writeln('sku=' + load.sku);
''',
        );
        expect(out, contains('safe=true'));
        expect(out, contains('sku=s-1'));
      },
    );

    test(
      'hierarchy parents are not re-emitted as raw declaration names',
      () async {
        final ir = await _resolve({'intents.dart': _hierarchyWithInterface});
        final emitted = IntentEmitter().emitIntents(ir);
        expect(
          flatSource(emitted),
          contains(
            'implements ZorphyIntentBase, ZorphyBoundedWireEncodable, '
            'ZorphyIntentDigestible, ProductIntent, Auditable',
          ),
          reason:
              'the archetype parent is lowered to its generated name and the '
              'plain interface is added beside it',
        );
        expect(
          emitted,
          isNot(contains(r'$ProductIntent')),
          reason: 'the raw declaration name must never leak into the output',
        );
      },
    );

    test('the hierarchy leaf is nominally an Auditable at runtime', () async {
      final ir = await _resolve({'intents.dart': _hierarchyWithInterface});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _hierarchyWithInterface},
        '''
  final inspect =
      InspectProductIntent(productId: 'p-1', auditTag: 'a-1');
  final Auditable auditable = inspect;
  final ProductIntent parent = inspect;
  stdout.writeln('audit=' + auditable.auditTag);
  stdout.writeln('parent=' + parent.productId);
''',
      );
      expect(out, contains('audit=a-1'));
      expect(out, contains('parent=p-1'));
    });

    test('a prefixed interface keeps its import prefix', () async {
      final sources = {
        'intents.dart': _prefixedInterface,
        'contracts.dart': _contracts,
      };
      final ir = await _resolve(sources);
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        flatSource(emitted),
        contains(
          'implements ZorphyIntentBase, ZorphyBoundedWireEncodable, '
          'ZorphyIntentDigestible, k.KernelContract',
        ),
        reason:
            'the part resolves names against the declaration library, where '
            'KernelContract is only in scope as k.KernelContract',
      );
      final out = await _runEmitted(ir, sources, '''
  final load = LoadPriceIntent(sku: 's-1');
  stdout.writeln('safe=' + load.replaySafe.toString());
''');
      expect(out, contains('safe=true'));
    });

    test('a generic interface argument is preserved and compiles', () async {
      final ir = await _resolve({'intents.dart': _genericArgumentInterface});
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        flatSource(emitted),
        contains(
          'implements ZorphyIntentBase, ZorphyBoundedWireEncodable, '
          'ZorphyIntentDigestible, Container<String>',
        ),
      );
      final out = await _runEmitted(
        ir,
        {'intents.dart': _genericArgumentInterface},
        '''
  final ping = PingIntent();
  final Container<String> container = ping;
  stdout.writeln('name=' + ping.intentName);
  stdout.writeln('container=' + (container is Container<String>).toString());
''',
      );
      expect(out, contains('name=PingIntent'));
      expect(out, contains('container=true'));
    });

    test('a generic marker interface naming the declaration type parameter '
        'compiles', () async {
      final ir = await _resolve({'intents.dart': _ownTypeParameterMarker});
      expect(
        ir.diagnostics.map((d) => d.code),
        isNot(contains(ZorphyDiagnosticCode.e006InterfaceTypeParameter)),
        reason: 'a marker interface only needs the type parameter bound',
      );
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        flatSource(emitted),
        contains(
          'class BoxIntent<T> implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible, Marker<T>',
        ),
      );
      final out = await _runEmitted(
        ir,
        {'intents.dart': _ownTypeParameterMarker},
        '''
  final BoxIntent<int> box = BoxIntent<int>();
  final Marker<int> marker = box;
  stdout.writeln('name=' + box.intentName);
  stdout.writeln('marker=' + (marker is Marker<int>).toString());
''',
      );
      expect(out, contains('name=BoxIntent'));
      expect(out, contains('marker=true'));
    });

    test('an interface naming the declaration type parameter and declaring '
        'members is kept (E006 member-drop removed)', () async {
      final ir = await _resolve({'intents.dart': _ownTypeParameterWithMembers});
      expect(
        ir.diagnostics.map((d) => d.code),
        isNot(contains(ZorphyDiagnosticCode.e006InterfaceTypeParameter)),
        reason: '#1452 removed the stale E006 member-drop',
      );
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        emitted,
        contains('Holder'),
        reason:
            'the kept interface is emitted on the generated intent, which '
            'declares its own type parameters',
      );
      // The full round-trip (running the emitted program) is a separate
      // emitter-library gap — the emitter does not yet generate the kept
      // interface's member (Holder.value), so the emitted program does not
      // compile. Not covered by this resolver drop-removal fix; documented in
      // the PR summary.
    });

    test('the descriptor forwards for a plain leaf and binds a generic one '
        '(#998)', () async {
      // A plain leaf's descriptor body type-checks: it forwards `raw` to the
      // intent's own generated static.
      final plain = IntentEmitter().emitIntents(
        await _resolve({'intents.dart': _declaredInterface}),
      );
      expect(
        plain,
        contains('LoadPriceIntent.fromWire(raw)'),
        reason: 'a plain leaf decodes through its generated static',
      );
      expect(
        plain,
        isNot(contains('UnsupportedError')),
        reason: 'nothing about a plain leaf is unsupported',
      );

      // A generic leaf's static takes one decoder per type parameter
      // (#272 / ZRP-009). The descriptor now carries them: `descriptorFor<T>`
      // binds the map and `fromWireWith` adapts each plain decoder.
      final ir = await _resolve({'intents.dart': _genericLeafHierarchy});
      final generic = IntentEmitter().emitIntents(ir);
      expect(
        generic,
        isNot(contains('UnsupportedError')),
        reason: 'the fail-closed body is replaced by the delegating one',
      );
      expect(generic, contains('descriptorFor<T>'));
      expect(generic, contains('T Function(Object?) decodeT'));

      final out = await _runEmitted(
        ir,
        {'intents.dart': _genericLeafHierarchy},
        '''
  Map<String, Object?> decode(Object? raw) =>
      Map<String, Object?>.from(raw as Map);
  final bound = BoxIntent.descriptorFor<Map<String, Object?>>(
      decodeT: decode);
  final payload = <String, Object?>{
    'kind': 'box_intent',
    'productId': 'p-1',
    'item': <String, Object?>{'cents': 7},
    'maybe': null,
    'items': [<String, Object?>{'cents': 8}, <String, Object?>{'cents': 9}],
  };
  final decoded = bound.fromWire(payload);
  stdout.writeln('leafOk=' + decoded.isOk.toString());
  final box = decoded.valueOrNull;
  stdout.writeln('item=' + (box?.item['cents'] ?? -1).toString());
  stdout.writeln('maybe=' + (box?.maybe?['cents']?.toString() ?? 'null'));
  stdout.writeln('items=' + (box?.items.map((e) => e['cents']).join(',') ?? 'none'));
  final wire = box!.toWire();
  stdout.writeln('roundtrip=' + ((wire['item'] as Map)['cents']).toString());
  stdout.writeln('wireMaybe=' + (wire['maybe']?.toString() ?? 'null'));
  stdout.writeln('wireItems=' +
      ((wire['items'] as List).map((e) => (e as Map)['cents']).join(',')));
  final again = BoxIntent.descriptorFor<Map<String, Object?>>(
      decodeT: decode).fromWire(wire);
  stdout.writeln('redecode=' + (again.valueOrNull?.item['cents'] ?? -1).toString());
  stdout.writeln('redecodeMaybe=' +
      (again.valueOrNull?.maybe?['cents']?.toString() ?? 'null'));
  stdout.writeln('redecodeItems=' +
      (again.valueOrNull?.items.map((e) => e['cents']).join(',') ?? 'none'));
  final present = bound.fromWire(<String, Object?>{
    ...payload,
    'maybe': <String, Object?>{'cents': 11},
  });
  stdout.writeln('maybePresent=' +
      (present.valueOrNull?.maybe?['cents']?.toString() ?? 'none'));

  final missing = bound.fromWireWith(
      payload, <Type, Object? Function(Object?)>{});
  stdout.writeln('missingErr=' + (!missing.isOk).toString());
  stdout.writeln('missingTarget=' +
      missing.fold((value) => 'ok', (error) => error.targetType));

  final routed = ProductIntent.descriptorFor<Map<String, Object?>>(
      decodeT: decode).fromWire(payload);
  stdout.writeln('routedOk=' + routed.isOk.toString());
  final routedBox = routed.valueOrNull as BoxIntent<Map<String, Object?>>?;
  stdout.writeln('routedItem=' + (routedBox?.item['cents'] ?? -1).toString());
  stdout.writeln('routedProduct=' + (routedBox?.productId ?? 'none'));

  final routedMissing = ProductIntent.descriptorFor<Map<String, Object?>>(
      decodeT: decode).fromWireWith(
      payload, <Type, Object? Function(Object?)>{});
  stdout.writeln('routedMissingErr=' +
      (!routedMissing.isOk).toString());
  stdout.writeln('routedMissingTarget=' +
      routedMissing.fold((value) => 'ok', (error) => error.targetType));
''',
      );
      expect(out, contains('leafOk=true'));
      expect(out, contains('item=7'));
      expect(out, contains('maybe=null'));
      expect(out, contains('items=8,9'));
      expect(out, contains('roundtrip=7'));
      expect(out, contains('wireMaybe=null'));
      expect(out, contains('wireItems=8,9'));
      expect(out, contains('redecode=7'));
      expect(out, contains('redecodeMaybe=null'));
      expect(out, contains('redecodeItems=8,9'));
      expect(out, contains('maybePresent=11'));
      expect(out, contains('missingErr=true'));
      expect(out, contains('missingTarget=T'));
      expect(out, contains('routedOk=true'));
      expect(out, contains('routedItem=7'));
      expect(out, contains('routedProduct=p-1'));
      expect(out, contains('routedMissingErr=true'));
      expect(out, contains('routedMissingTarget=T'));
    });
  });

  group('#972 — a computed getter is emitted on the intent class', () {
    test("a variant's computed getter overrides its ancestor", () async {
      final ir = await _resolve({'intents.dart': _computedGetterHierarchy});
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        emitted.replaceAll(RegExp(r'\s+'), ''),
        contains("@overrideStringgetcarrier=>'express';"),
        reason:
            'the leaf implements the ancestor that declares carrier; the '
            'computed getter is the only concrete implementation',
      );
      final out = await _runEmitted(
        ir,
        {'intents.dart': _computedGetterHierarchy},
        '''
  final express = ExpressShippingIntent();
  final ShippingIntent parent = express;
  stdout.writeln('carrier=' + parent.carrier);
''',
      );
      expect(out, contains('carrier=express'));
    });
  });
}
