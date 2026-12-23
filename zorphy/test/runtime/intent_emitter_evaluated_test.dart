// Runtime-tagged coverage for `IntentEmitter` (arrrrny/zorphy#883).
//
// The mutation sweep grades a file only through `test/runtime`, while the
// intent emitter's output was asserted only in `test/generation` /
// `test/emission` (the process-spawning proof layer). These assertions reach
// the emitter from the runtime suite: one rich hierarchy is resolved
// in-process through the real `HierarchyResolver`, emitted through the real
// `IntentEmitter`, and the emitted surface is pinned exactly.
//
// Every assertion exists to make a mutant of the emitter observable:
//   - the annotation import constant;
//   - sealed root vs abstract intermediate vs concrete leaf modifiers;
//   - the full `implements` chain of every emitted class;
//   - the constructor and the deduped payload of a leaf that redeclares an
//     inherited field;
//   - the `$`-prefix stripping of generic payload types;
//   - the `maxDepth` recursion bound the boundary codec threads through.
@Timeout(Duration(minutes: 2))
@Tags(['analyzer'])
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/flat_source.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// A sealed root with an abstract intermediate and a leaf that redeclares the
/// root's field, a sibling leaf whose payload covers nullable, enum, generic
/// and map-of-generic fields, and a standalone intent with no hierarchy.
const _fixtures =
    '''
$_annotationImport
part 'intents.zorphy.dart';

enum ProductKind { book, gadget }

@ZorphyValue(discriminator: 'kind')
abstract class \$CommandData {
  String get note;
}

@ZorphyIntent(replaySafe: false, discriminator: 'intentKind')
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$MiddleIntent implements \$ProductIntent {
  int get count;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$MiddleIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$DeleteProductIntent implements \$ProductIntent {
  @override
  String get productId;
  String? get reason;
  List<\$CommandData> get commands;
  Map<String, \$CommandData?>? get labels;
  ProductKind get kind;
}

@ZorphyIntent(replaySafe: false)
abstract class \$PingIntent {
  String get nonce;
}
''';

/// Resolves [source] as the generator would see the library: the fixture lives
/// under the package so the analyzer resolves `package:` imports from this
/// package's own `package_config.json`.
Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.intent_emitter_883_tmp').absolute
    ..createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  try {
    File('${fixture.path}/intents.dart').writeAsStringSync(source);
    final libraryPath = '${fixture.path}/intents.dart';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final resolved =
          await collection
                  .contextFor(libraryPath)
                  .currentSession
                  .getResolvedLibrary(libraryPath)
              as ResolvedLibraryResult;
      return HierarchyResolver.resolveLibrary(resolved.element);
    } finally {
      await collection.dispose();
    }
  } finally {
    root.deleteSync(recursive: true);
  }
}

/// The emitted block of one class: from its class declaration to the next
/// class declaration (or the end of the fragment).
///
/// Both ends anchor on a whole declaration at the start of a line. A plain
/// `indexOf('class $className')` is not enough: `DeleteProductIntent` also
/// prefixes the `DeleteProductIntentCopyWith` interface, so the block used to
/// begin at the interface and run through every later carrier. The modifier
/// list is open (`class`, `sealed class`, `abstract class`, `abstract
/// interface class`, `final class`, …) because #1137 added the copyWith
/// surface to the fragment.
String _block(String emitted, String className) {
  final declaration = RegExp(
    r'^(?:[\w]+ )*class ' + RegExp.escape(className) + r'(?![\w])',
    multiLine: true,
  ).firstMatch(emitted);
  if (declaration == null) fail('no class $className in:\n$emitted');
  final start = declaration.start;
  final next = RegExp(
    r'^(?:[\w]+ )*class ',
    multiLine: true,
  ).firstMatch(emitted.substring(declaration.end));
  final end = next == null ? emitted.length : declaration.end + next.start;
  return emitted.substring(start, end);
}

void main() {
  late String emitted;

  setUpAll(() async {
    final ir = await _resolve(_fixtures);
    emitted = IntentEmitter().emitIntents(ir);
  });

  test('annotationImportUrl names the annotation package library', () {
    // A mutant that rewrites the constant's `/` would still emit valid Dart;
    // only an exact assertion observes it.
    expect(
      annotationImportUrl,
      'package:zorphy_annotation/zorphy_annotation.dart',
    );
  });

  test('every emitted class carries its archetype modifier and parents', () {
    final headers = RegExp(r'(?:sealed |abstract )?class \w+ implements [^{]+')
        .allMatches(flatSource(emitted))
        .map((match) => match.group(0)!.trim())
        .toList();

    expect(headers, [
      'sealed class ProductIntent implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible',
      'abstract class MiddleIntent implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible, ProductIntent',
      'class DeleteProductIntent implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible, ProductIntent',
      // #1137 gives every concrete leaf a copyWith surface: the interface
      // (which implements nothing, so it is not matched here) plus its carrier.
      'class _DeleteProductIntentCopyWith implements DeleteProductIntentCopyWith',
      'class InspectProductIntent implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible, MiddleIntent, '
          'ProductIntent',
      'class _InspectProductIntentCopyWith implements InspectProductIntentCopyWith',
      'class PingIntent implements ZorphyIntentBase, '
          'ZorphyBoundedWireEncodable, ZorphyIntentDigestible',
      'class _PingIntentCopyWith implements PingIntentCopyWith',
      // The descriptor classes are emitted classes too (`intent_emitter.dart`
      // line 155 gives each one `ZorphyIntentDescriptor<Name>`), so "every
      // emitted class" covers them. Listing them keeps the assertion about the
      // whole fragment instead of silently narrowing it to the payload types.
      'class _ProductIntentDescriptor implements '
          'ZorphyIntentDescriptor<ProductIntent>',
      'class _MiddleIntentDescriptor implements '
          'ZorphyIntentDescriptor<MiddleIntent>',
      'class _DeleteProductIntentDescriptor implements '
          'ZorphyIntentDescriptor<DeleteProductIntent>',
      'class _InspectProductIntentDescriptor implements '
          'ZorphyIntentDescriptor<InspectProductIntent>',
      'class _PingIntentDescriptor implements ZorphyIntentDescriptor<PingIntent>',
    ]);
  });

  test('each class declares its payload constructor exactly once', () {
    for (final entry in {
      'ProductIntent': 'ProductIntent({required this.productId});',
      'MiddleIntent':
          'MiddleIntent({required this.count, '
          'required this.productId});',
      // A collection field is a plain parameter snapshotted in the
      // initializer list (#1280), so it is no longer a field formal.
      'DeleteProductIntent':
          'DeleteProductIntent({ required this.productId, '
          'this.reason, required List<CommandData> commands, '
          'Map<String, CommandData?>? labels, required this.kind, }) '
          ': commands = List<CommandData>.unmodifiable(commands), '
          'labels = labels == null ? null : '
          'Map<String, CommandData?>.unmodifiable(labels);',
      'InspectProductIntent':
          'InspectProductIntent({required this.count, '
          'required this.productId});',
      'PingIntent': 'PingIntent({required this.nonce});',
    }.entries) {
      expect(
        flatSource(_block(emitted, entry.key)),
        contains(entry.value),
        reason: 'constructor of ${entry.key}',
      );
    }
  });

  test('a redeclared inherited field is emitted once, in payload order', () {
    // DeleteProductIntent declares `productId` itself AND inherits it from
    // ProductIntent. The payload keeps the nearest declaration and appears
    // once; the generic `$`-prefixed types arrive stripped. Only class-level
    // fields (two-space indent) are matched, never a method-local `final`.
    final fields = RegExp(r'^  final [^;]+;', multiLine: true)
        .allMatches(_block(emitted, 'DeleteProductIntent'))
        .map((match) => match.group(0)!.trim())
        .toList();

    expect(fields, [
      'final String productId;',
      'final String? reason;',
      'final List<CommandData> commands;',
      'final Map<String, CommandData?>? labels;',
      'final ProductKind kind;',
    ]);
  });

  test('an intent whose payload claims both registry names emits no '
      'descriptor field', () async {
    // `_descriptorFieldName` answers null when both candidate names are taken
    // by instance members: a static field cannot share either. A mutant of that
    // guard emits a field with no name, which is invalid Dart.
    final ir = await _resolve("""
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$CrowdedIntent {
  String get descriptor;
  String get intentDescriptor;
}
""");
    final emitted = IntentEmitter().emitIntents(ir);
    final block = _block(emitted, 'CrowdedIntent');
    expect(
      block,
      isNot(contains('ZorphyIntentDescriptor')),
      reason:
          'neither `descriptor` nor `intentDescriptor` is free for a static '
          'field, so no descriptor registry entry is emitted',
    );
    expect(block, contains('final String descriptor;'));
  });

  test('a computed getter that overrides an inherited member carries '
      '@override', () async {
    // The narrowed #972 rule makes a body-carrying getter computed only when it
    // overrides an inherited name, so `inheritedNames` is what decides the
    // annotation. Dropping it leaves valid Dart that no longer states the
    // relationship.
    final ir = await _resolve("""
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BaseIntent {
  String get label;
}

@ZorphyIntent(replaySafe: true)
abstract class \$DerivedIntent implements \$BaseIntent {
  @override
  String get label => 'fixed';
}
""");
    final emitted = IntentEmitter().emitIntents(ir);
    final block = _block(emitted, 'DerivedIntent');
    expect(
      block,
      contains('@override'),
      reason: 'the getter overrides the ancestor the class implements',
    );
    expect(block, contains("get label => 'fixed'"));
  });

  test('a computed getter keeps its source nullability in the IR', () async {
    // `_typeText` strips a trailing `?` (a field re-applies nullability from a
    // separate flag); a getter has no such flag, so the IR puts the source `?`
    // back. Both suffixes must round-trip: a non-nullable getter must not gain
    // a `?` and a nullable one must not lose it.
    final ir = await _resolve("""
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$NullBaseIntent {
  String get label;
  String? get note;
}

@ZorphyIntent(replaySafe: true)
abstract class \$NullDerivedIntent implements \$NullBaseIntent {
  @override
  String get label => 'fixed';
  @override
  String? get note => null;
}
""");
    final derived = ir.nodes.values.singleWhere(
      (node) => node.cleanName == 'NullDerivedIntent',
    );
    final byName = {
      for (final getter in derived.computedGetters)
        getter.name: getter.returnType,
    };
    expect(byName['label'], 'String');
    expect(byName['note'], 'String?');
  });

  test('a generic leaf binds its decoder and its sealed root routes to it '
      '(#998)', () async {
    final ir = await _resolve("""
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> implements \$ProductIntent {
  T get item;
}
""");
    final flat = flatSource(IntentEmitter().emitIntents(ir));
    // The descriptor is generic over the subtree's type parameters on BOTH
    // sides: the leaf that decodes and the root that routes.
    expect(
      flat,
      contains(
        'class _BoxIntentDescriptor<T> implements '
        'ZorphyIntentDescriptor<BoxIntent<T>>',
      ),
    );
    expect(
      flat,
      contains(
        'class _ProductIntentDescriptor<T> implements '
        'ZorphyIntentDescriptor<ProductIntent>',
      ),
    );
    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<BoxIntent<T>> descriptorFor<T>({ '
        'required T Function(Object?) decodeT, })',
      ),
    );
    expect(
      flat,
      contains(
        'static ZorphyIntentDescriptor<ProductIntent> descriptorFor<T>({ '
        'required T Function(Object?) decodeT, })',
      ),
    );
    // The root's route is discriminator-aware and binds the leaf's decoder
    // from the map; the leaf adapts a plain decoder to the codec contract.
    expect(flat, contains("if (tag == 'box_intent')"));
    expect(flat, contains("expected: 'a decoder for T'"));
    expect(flat, contains('return BoxIntent.fromWire<T>(raw, boundT);'));
  });

  test('the boundary codec threads the maxDepth bound into every class', () {
    // Every `maxDepth` the fragment names - the fromWire/toWire defaults and
    // the nested codec calls - carries the same 64 bound, never its negation.
    final bounds = RegExp(r'maxDepth(:| = )(-?\d+)')
        .allMatches(emitted)
        .map((match) => match.group(2))
        .toSet();
    expect(bounds, {'64'});
    for (final name in [
      'ProductIntent',
      'MiddleIntent',
      'DeleteProductIntent',
      'InspectProductIntent',
      'PingIntent',
    ]) {
      expect(
        _block(emitted, name),
        contains('depth > maxDepth'),
        reason: 'the recursion guard of $name',
      );
    }
  });
}
