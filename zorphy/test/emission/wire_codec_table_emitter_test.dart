// Paired test for zorphy/lib/src/emission/wire_codec_table_emitter.dart
// (arrrrny/zorphy#1187): the generated typed wire codec tables for
// @ZorphyIntent and @ZorphyUnion families.

// The first analyzer fixture resolution costs ~25s under load; the default
// 30s timeout is too close to that (review finding on #1188).
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/wire_codec_table_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/flat_source.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Every fixture is written under here; one `tearDownAll` removes it.
final _tmpRoot = Directory('test/.wire_codec_table_tmp');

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

String _emit(PolymorphicIr ir, {Set<String>? onlyNodeQualNames}) {
  final specs = const WireCodecTableEmitter().tableSpecs(
    ir,
    onlyNodeQualNames: onlyNodeQualNames,
  );
  return ZorphyEmitter.shared.emitSpecs(specs);
}

const _families =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$CartIntent {
  String get cartId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$AddToCartIntent implements \$CartIntent {
  String get sku;
}

@ZorphyIntent(replaySafe: true)
abstract class \$RemoveFromCartIntent implements \$CartIntent {
  String get sku;
}

@ZorphyUnion()
abstract class \$PaymentStatus {
  factory \$PaymentStatus.paid(int amount) = \$Paid;
  factory \$PaymentStatus.refunded(String reason) = \$Refunded;
}

@ZorphyValue()
class \$Paid implements \$PaymentStatus {
  final int amount;
  const \$Paid(this.amount);
}

@ZorphyValue()
class \$Refunded implements \$PaymentStatus {
  final String reason;
  const \$Refunded(this.reason);
}

@ZorphyEntity(principalKey: #id)
abstract class \$Order {
  String get id;
}
''';

/// The resolved [_families] IR, resolved once: the first analyzer fixture
/// resolution is the ~25s the default timeout could not cover, so the tests
/// that share this fixture must not each pay it (review finding on #1188).
Future<PolymorphicIr>? _familiesIr;

Future<PolymorphicIr> _resolveFamilies() =>
    _familiesIr ??= _resolve({'intents.dart': _families});

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('emits one typed table per intent and union family, none for an '
      'entity', () async {
    final ir = await _resolveFamilies();
    final flat = flatSource(_emit(ir));

    // One table per codec family root, typed to that root.
    expect(flat, contains('final class CartIntentWireCodecs'));
    expect(flat, contains('final class PaymentStatusWireCodecs'));
    expect(
      flat,
      isNot(contains('OrderWireCodecs')),
      reason: 'an entity family is not a wire codec table family',
    );
    expect(
      flat,
      contains('static final ZorphyWireCodecTable<CartIntent> table'),
    );

    // Every concrete archetype maps to its existing generated codec pair.
    expect(flat, contains("typeName: 'add_to_cart_intent'"));
    expect(flat, contains("typeName: 'remove_from_cart_intent'"));
    expect(
      flat,
      contains('matches: (Object? value) => value is AddToCartIntent'),
    );
    expect(flat, contains('encode: (CartIntent value) => value.toWire()'));
    expect(
      flat,
      contains(
        'decode: (Map<String, Object?> wire) => '
        'AddToCartIntent.fromWire(wire).valueOrNull',
      ),
    );

    // The union family carries its variant tags the same way.
    expect(flat, contains("typeName: 'paid'"));
    expect(flat, contains("typeName: 'refunded'"));
    expect(flat, contains('encode: (PaymentStatus value) => value.toWire()'));
  });

  test(
    'a concrete generic leaf is skipped: it has no zero-arg fromWire',
    () async {
      final ir = await _resolve({
        'intents.dart':
            '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$BoxIntent {
  String get label;
}

@ZorphyIntent(replaySafe: true)
abstract class \$ValueBoxIntent<T> implements \$BoxIntent {
  T get value;
}
''',
      });
      final flat = flatSource(_emit(ir));
      // The only concrete leaf is generic, so the family has no table at all:
      // a generic leaf's fromWire takes decoders the table cannot supply.
      expect(flat, isNot(contains('BoxIntentWireCodecs')));
    },
  );

  test('only nodes the emitting library declares are mapped', () async {
    final ir = await _resolveFamilies();
    final addToCart = ir.nodes.values.singleWhere(
      (node) => node.cleanName == 'AddToCartIntent',
    );
    final flat = flatSource(
      _emit(ir, onlyNodeQualNames: {addToCart.qualifiedName}),
    );
    expect(flat, contains("typeName: 'add_to_cart_intent'"));
    expect(flat, isNot(contains("typeName: 'remove_from_cart_intent'")));
    expect(flat, isNot(contains("typeName: 'paid'")));
  });

  test('a library with no intent or union family emits nothing', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Order {
  String get id;
}

@ZorphyValue()
abstract class \$Money {
  int get cents;
}
''',
    });
    expect(_emit(ir), isEmpty);
  });

  test('concrete leaves are walked depth-first in declaration order', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$TreeIntent {
  String get id;
}

@ZorphyIntent(replaySafe: false)
abstract class \$BranchIntent implements \$TreeIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$LeftIntent implements \$BranchIntent {}

@ZorphyIntent(replaySafe: true)
abstract class \$RightIntent implements \$TreeIntent {}
''',
    });
    final flat = flatSource(_emit(ir));
    final left = flat.indexOf("typeName: 'left_intent'");
    final right = flat.indexOf("typeName: 'right_intent'");
    expect(left, isNonNegative);
    expect(right, isNonNegative);
    // Depth-first: the branch's leaf precedes the root's later sibling. A
    // breadth-first walk lists the shallower RightIntent first.
    expect(left, lessThan(right));
  });

  test(
    'the emitted entry carries a violation-preserving decodeResult that '
    'forwards mode/maxDepth to the leaf fromWire (#1451 item 6)',
    () async {
      final ir = await _resolveFamilies();
      final flat = flatSource(_emit(ir));
      expect(flat, contains('decodeResult:'));
      expect(
        flat,
        contains('mode ?? ZorphyWireMode.tolerant'),
        reason: 'the decodeResult must forward the optional mode to the leaf '
            'fromWire with the tolerant default',
      );
      expect(
        flat,
        contains('maxDepth ?? 64'),
        reason: 'the decodeResult must forward the optional maxDepth to the '
            'leaf fromWire with the 64 default',
      );
      expect(
        flat,
        contains('mode: mode ?? ZorphyWireMode.tolerant'),
        reason: 'the violation-preserving decode must call the leaf fromWire '
            'with the policy, not just .valueOrNull',
      );
    },
  );

  test('a re-rooted leaf emits no leaf-named table', () async {
    final ir = await _resolveFamilies();
    final addToCart = ir.nodes.values.singleWhere(
      (node) => node.cleanName == 'AddToCartIntent',
    );
    expect(addToCart.isSealedRoot, isFalse);
    final reRooted = PolymorphicIr(
      nodes: ir.nodes,
      roots: [addToCart],
      diagnostics: ir.diagnostics,
    );
    // The family table belongs to the library that declares the family ROOT;
    // a leaf's library must not mint `AddToCartIntentWireCodecs`.
    expect(_emit(reRooted), isEmpty);
  });
}
