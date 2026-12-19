// Proof-layer end-to-end coverage for the generated wire codec tables
// (arrrrny/zorphy#1187): the composed part is written to a real library and
// EXECUTED, so a table that only looks right in source is not enough.
//
// The table's round trip has to hold against the real generated
// `toWire()`/`fromWire()` pair, and an unknown type name has to fail closed to
// `null` at runtime, not throw.
//
// This lives in the proof layer, not `test/runtime/`: the fast mutation scope
// must stay process-spawn free (issue #392, `mutation_scope_guard_test.dart`),
// and a spawned `dart run` is exactly the spawn that guard refuses. The
// in-process half stays in `test/emission/wire_codec_table_evaluated_test.dart`
// so the sweep still grades the composed source.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

/// Every fixture is written under here; one `tearDownAll` removes it.
///
/// Distinct from `test/.wire_codec_runtime_tmp`: the runtime half of this
/// coverage may run in the same `dart test -j 2` invocation, and a shared root
/// means one file's `tearDownAll` deletes the other's fixture mid-run.
final _tmpRoot = Directory('test/.wire_codec_e2e_tmp');

const _fixture = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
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
''';

const _runner = r'''
import 'intents.dart';

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final add = AddToCartIntent(cartId: 'cart-1', sku: 'sku-1');
  final cartTable = CartIntentWireCodecs.table;

  check(
    cartTable.typeNames.toList().join(',') ==
        'add_to_cart_intent,remove_from_cart_intent',
    'typeNames: ${cartTable.typeNames.toList()}',
  );
  check(
    cartTable.typeNameOf(add) == 'add_to_cart_intent',
    'typeNameOf: ${cartTable.typeNameOf(add)}',
  );
  final wire = cartTable.encodeWire(add);
  check(
    wire != null && wire['kind'] == 'add_to_cart_intent',
    'encodeWire: $wire',
  );
  final decoded = cartTable.decodeWire('add_to_cart_intent', wire!);
  check(decoded == add, 'round trip: $decoded != $add');

  // Fail closed: an unknown type name and an unregistered value answer null.
  check(
    cartTable.decodeWire('not_a_type', const <String, Object?>{}) == null,
    'unknown type decoded',
  );
  check(cartTable.typeNameOf('not an intent') == null, 'unknown type named');
  check(cartTable.encodeWire('not an intent') == null, 'unknown type encoded');

  final paid = Paid(5);
  final statusTable = PaymentStatusWireCodecs.table;
  check(statusTable.typeNameOf(paid) == 'paid', 'union typeNameOf');
  final statusWire = statusTable.encodeWire(paid);
  final statusDecoded = statusTable.decodeWire('paid', statusWire!);
  check(statusDecoded == paid, 'union round trip: $statusDecoded != $paid');

  print('WIRE_CODEC_TABLE_OK');
}
''';

Future<PolymorphicIr> _resolve() async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  File('${fixture.path}/intents.dart').writeAsStringSync(_fixture);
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
}

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('the generated table compiles and round-trips at runtime', () async {
    final ir = await _resolve();
    final part = const ArchetypeComposer().compose(ir);

    final dir = _tmpRoot.absolute.createTempSync('run_');
    File('${dir.path}/intents.dart').writeAsStringSync(_fixture);
    File('${dir.path}/intents.zorphy.dart').writeAsStringSync(
      "// ignore_for_file: type=lint\npart of 'intents.dart';\n\n$part",
    );
    File('${dir.path}/runner.dart').writeAsStringSync(_runner);

    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      '${dir.path}/runner.dart',
    ], workingDirectory: Directory.current.path);
    expect(
      result.exitCode,
      0,
      reason:
          'the generated table must compile and run:\n'
          'stdout:\n${result.stdout}\n'
          'stderr:\n${result.stderr}',
    );
    expect(result.stdout, contains('WIRE_CODEC_TABLE_OK'));
  });
}
