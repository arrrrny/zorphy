import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:test/test.dart';

/// The annotated fixture both wire-codec table halves resolve and execute.
///
/// Shared so the in-process assertions
/// (`wire_codec_table_evaluated_test.dart`) and the spawned round trip
/// (`wire_codec_table_runtime_test.dart`) cannot drift apart; each test file
/// still owns its own temp root.
const wireCodecTableFixture = '''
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

/// Resolves [wireCodecTableFixture] from a fresh directory inside [tmpRoot].
Future<PolymorphicIr> resolveWireCodecTableFixture(Directory tmpRoot) async {
  final root = tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
  File('${fixture.path}/intents.dart').writeAsStringSync(wireCodecTableFixture);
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
