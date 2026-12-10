// E2E for arrrrny/zorphy#844 (ZRP-W2): every `@ZorphyIntent` class carries a
// generated `static const ZorphyIntentDescriptor<I> descriptor` whose
// `intentName` / `replaySafe` / `discriminator` / `fromWire` are the SINGLE
// source of truth the runtime reads — instead of the replay decision being made
// a second time by hand at `ZfaSupervisor.registerUseCase`, and instead of the
// durable intent name being `runtimeType.toString()`.
//
// Runtime tests, in the #189 style: the composed fragment (the production
// `ArchetypeComposer` output, not an emitter in isolation) is written into a
// temp package, compiled and EXECUTED, and every acceptance criterion of the
// issue is asserted against the running generated code.
//
// Coverage (the issue's acceptance gate):
//   - every intent node — sealed root, abstract intermediate, concrete leaf and
//     standalone intent — carries the `descriptor` registry field;
//   - `descriptor.intentName` defaults to the generated class name and follows
//     `@ZorphyIntent(name: ...)`;
//   - `descriptor.replaySafe` is the annotation's own decision on every node;
//   - `descriptor.discriminator` is the hierarchy's wire key;
//   - `descriptor.fromWire` and the entity-style static `fromWire` agree for the
//     same payload, and both answer `BoundaryErr` on an unknown discriminator;
//   - the emitted identity surface never needs `runtimeType.toString()`.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/provision_example_fixture.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.intent_descriptor_tmp');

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
/// [sources] and runs [body] as a test program, returning its stdout block.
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

Map<String, String> _lines(String out) => {
  for (final line in out.split('\n'))
    if (line.contains('='))
      line.substring(0, line.indexOf('=')): line.substring(
        line.indexOf('=') + 1,
      ),
};

/// A sealed intent root (replay-unsafe baseline), two leaves that decide for
/// themselves, a standalone intent that declares its own `name`, and an intent
/// whose payload field is literally called `descriptor`.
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

@ZorphyIntent(replaySafe: true, name: 'refreshListings')
abstract class \$RefreshListingsIntent {
  String get query;
}

@ZorphyIntent(replaySafe: true)
abstract class \$RenameIntent {
  String get descriptor;
}

// A three-level hierarchy: the abstract intermediate is the one class shape
// that takes the `abstract = true` (not `sealed`) branch of the class spec.
@ZorphyIntent(replaySafe: true)
abstract class \$OrderIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$UpdateOrderIntent implements \$OrderIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$RenameOrderIntent implements \$UpdateOrderIntent {
  String get label;
}

// A payload occupying BOTH registry names: the emitter must yield, emitting no
// registry field and no descriptor class rather than an uncompilable class.
@ZorphyIntent(replaySafe: true)
abstract class \$FullyOccupiedIntent {
  String get descriptor;
  String get intentDescriptor;
}

// A declared name and discriminator carrying the two characters a plain
// string literal would reinterpret: `\$` starts an interpolation and `\\` an
// escape.
@ZorphyIntent(
  replaySafe: true,
  name: r'pay\$now\\path',
  discriminator: r'\$k\\ind',
)
abstract class \$EscapedNameIntent {
  String get label;
}

@ZorphyValue()
abstract class \$Money {
  int get cents;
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

  group('#844 — declared intent descriptor', () {
    test('every intent node carries a descriptor registry field', () {
      final emitted = const ArchetypeComposer().compose(ir);
      for (final name in const [
        'ProductIntent',
        'InspectProductIntent',
        'DeleteProductIntent',
        'RefreshListingsIntent',
      ]) {
        expect(
          emitted,
          contains('static const ZorphyIntentDescriptor<$name> descriptor'),
          reason: '$name must expose the descriptor registry field',
        );
        expect(
          emitted,
          contains('implements ZorphyIntentDescriptor<$name>'),
          reason: '$name must have its descriptor implementation class',
        );
      }
    });

    test('a payload field named `descriptor` moves the registry', () {
      // A static and an instance member may not share a name, so the registry
      // must yield to the payload field — never emit an uncompilable class.
      final emitted = const ArchetypeComposer().compose(ir);
      expect(
        emitted,
        contains(
          'static const ZorphyIntentDescriptor<RenameIntent> intentDescriptor',
        ),
      );
    });

    test('an abstract intermediate carries the descriptor registry', () {
      // A node with both a supertype and a subtype: the `abstract = true`
      // branch, not the sealed root's.
      final emitted = const ArchetypeComposer().compose(ir);
      expect(
        emitted,
        contains(
          'static const ZorphyIntentDescriptor<UpdateOrderIntent> descriptor',
        ),
      );
      expect(
        emitted,
        contains('implements ZorphyIntentDescriptor<UpdateOrderIntent>'),
      );
    });

    test('an intent occupying both registry names emits no descriptor', () {
      // `_descriptorFieldName` answers null when the payload declares both
      // `descriptor` and `intentDescriptor`: no registry field, no descriptor
      // class. A regression here would emit an uncompilable class.
      final emitted = const ArchetypeComposer().compose(ir);
      expect(
        emitted,
        isNot(contains('ZorphyIntentDescriptor<FullyOccupiedIntent>')),
      );
    });

    test('the IR resolves the declared name, class name by default', () {
      // The default is the generated CLASS name — the value
      // `runtimeType.toString()` produced on the identity path before the
      // descriptor existed — and the polymorphic tag stays snake_case.
      final inspect = ir.nodeFor(r'$InspectProductIntent');
      expect(inspect, isNotNull);
      expect(inspect!.intentName, 'InspectProductIntent');
      expect(inspect.discriminatorValue, 'inspect_product_intent');

      final refresh = ir.nodeFor(r'$RefreshListingsIntent');
      expect(refresh!.intentName, 'refreshListings');

      // Not an identity surface: every other archetype resolves no intent name.
      expect(ir.nodeFor(r'$Money')!.intentName, isNull);
    });

    test('descriptor agrees with the annotation on every node', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  stdout.writeln('rootName=' + ProductIntent.descriptor.intentName);
  stdout.writeln('rootSafe=' + ProductIntent.descriptor.replaySafe.toString());
  stdout.writeln('inspectName=' +
      InspectProductIntent.descriptor.intentName);
  stdout.writeln('inspectSafe=' +
      InspectProductIntent.descriptor.replaySafe.toString());
  stdout.writeln('deleteSafe=' +
      DeleteProductIntent.descriptor.replaySafe.toString());
  stdout.writeln('refreshName=' +
      RefreshListingsIntent.descriptor.intentName);
  stdout.writeln('escapedName=' + EscapedNameIntent.descriptor.intentName);
  stdout.writeln('escapedInstance=' +
      EscapedNameIntent(label: 'x').intentName);
  stdout.writeln('escapedDiscriminator=' +
      EscapedNameIntent.descriptor.discriminator);
  stdout.writeln('discriminator=' + ProductIntent.descriptor.discriminator);
  // The registry is the SAME single source of truth the instance reads.
  stdout.writeln('inspectAgrees=' +
      (InspectProductIntent(productId: 'p-1').intentName ==
              InspectProductIntent.descriptor.intentName)
          .toString());
''',
      );
      final lines = _lines(out);

      expect(lines['rootName'], 'ProductIntent');
      expect(lines['inspectName'], 'InspectProductIntent');
      expect(lines['refreshName'], 'refreshListings');
      expect(
        lines['escapedName'],
        r'pay$now\path',
        reason: 'a generated literal must preserve \$ and \\ verbatim',
      );
      expect(lines['escapedInstance'], r'pay$now\path');
      expect(
        lines['escapedDiscriminator'],
        r'$k\ind',
        reason: 'the discriminator literal preserves \$ and \\ verbatim too',
      );
      expect(lines['rootSafe'], 'false', reason: 'the root baseline');
      expect(lines['inspectSafe'], 'true', reason: 'the leaf overrides it');
      expect(lines['deleteSafe'], 'false');
      expect(lines['discriminator'], 'kind');
      expect(lines['inspectAgrees'], 'true');
    });

    test('descriptor.fromWire agrees with the static fromWire', () async {
      final out = await _runComposed(
        ir,
        {'intents.dart': _fixtures},
        '''
  final payload = <String, Object?>{
    'kind': 'inspect_product_intent',
    'productId': 'p-1',
  };
  final viaStatic = ProductIntent.fromWire(payload);
  final viaDescriptor = ProductIntent.descriptor.fromWire(payload);
  stdout.writeln('staticOk=' + (viaStatic is BoundaryOk).toString());
  stdout.writeln('descriptorOk=' + (viaDescriptor is BoundaryOk).toString());
  stdout.writeln('sameType=' +
      (viaDescriptor.valueOrNull.runtimeType ==
              viaStatic.valueOrNull.runtimeType)
          .toString());
  stdout.writeln('sameProduct=' +
      ((viaDescriptor.valueOrNull as InspectProductIntent?)?.productId ==
              (viaStatic.valueOrNull as InspectProductIntent?)?.productId)
          .toString());

  final unknown = <String, Object?>{'kind': 'no_such_intent'};
  final staticUnknown = ProductIntent.fromWire(unknown);
  final descriptorUnknown = ProductIntent.descriptor.fromWire(unknown);
  stdout.writeln('staticUnknownErr=' +
      (staticUnknown is BoundaryErr).toString());
  stdout.writeln('descriptorUnknownErr=' +
      (descriptorUnknown is BoundaryErr).toString());
  stdout.writeln('descriptorUnknownType=' +
      ((descriptorUnknown as BoundaryErr).targetType.toString()));

  final leaf = InspectProductIntent.descriptor.fromWire(<String, Object?>{
    'kind': 'inspect_product_intent',
    'productId': 'p-9',
  });
  stdout.writeln('leafProduct=' +
      ((leaf.valueOrNull as InspectProductIntent?)?.productId ?? 'none'));
''',
      );
      final lines = _lines(out);

      expect(lines['staticOk'], 'true');
      expect(lines['descriptorOk'], 'true');
      expect(lines['sameType'], 'true');
      expect(lines['sameProduct'], 'true');
      expect(lines['staticUnknownErr'], 'true');
      expect(lines['descriptorUnknownErr'], 'true');
      expect(lines['descriptorUnknownType'], 'ProductIntent');
      expect(lines['leafProduct'], 'p-9');
    });

    test('the shared example fixture covers both replay decisions', () {
      // The committed build_runner fixture (`example/lib/v3_archetypes`) is
      // the repo's contract-test fixture, and it already declares a
      // replay-safe intent (`InspectProductIntent`) beside a hierarchy whose
      // root is replay-UNSAFE (`CartIntent`) with one safe and one unsafe leaf
      // — the exact matrix the issue asks the fixture to carry, now with a
      // descriptor on every node.
      final body = provisionExampleFixture();
      for (final name in const [
        'InspectProductIntent',
        'CartIntent',
        'AddToCartIntent',
        'RemoveFromCartIntent',
      ]) {
        expect(
          body,
          contains('static const ZorphyIntentDescriptor<$name> descriptor'),
          reason: '$name must expose the descriptor from the shared fixture',
        );
      }
      expect(body, contains('bool get replaySafe => true;'));
      expect(body, contains('bool get replaySafe => false;'));
    });

    test('the emitted identity surface needs no runtimeType.toString()', () {
      final emitted = const ArchetypeComposer().compose(ir);
      expect(
        emitted,
        isNot(contains('runtimeType.toString()')),
        reason:
            'the descriptor is the AOT-stable replacement for '
            '`runtimeType.toString()` on the identity path',
      );
    });
  });
}
