// Regression proof for arrrrny/zorphy#1182: a field whose type is a WIRE type
// outside the patch's hierarchy must round-trip through that type's own
// `fromWire`/`toWire`, exactly like the entity boundary codec already does
// (the #1035 fix, whose patch-side remainder this issue is).
//
// The fixture is driven through the REAL `zorphySharedPartBuilder` (analyzer
// resolution + archetype composer), so the assertion covers the whole chain:
// the resolver's `wireElementTypes` -> the composer's patch fields -> the
// `PolymorphicPatchEmitter` wire expressions.

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/flat_source.dart';
import '../support/shared_part_builder_harness.dart';

/// A host entity carrying a field typed by a wire type that belongs to NO
/// emitted hierarchy: `PriceWire` declares the Zorphy wire contract itself
/// (static `fromWire` -> `ZorphyBoundaryResult`, instance `toWire`).
const _fixture = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'nodes.zorphy.dart';

class PriceWire {
  const PriceWire(this.amount);

  final double amount;

  static ZorphyBoundaryResult<PriceWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) {
    final violations = <FieldViolation>[];
    final amount = ZorphyPatchWire.asDouble(raw['amount'], '/amount', violations);
    if (violations.isNotEmpty) {
      return BoundaryErr<PriceWire>(
        targetType: 'PriceWire',
        violations: violations,
      );
    }
    return BoundaryOk<PriceWire>(PriceWire(amount!));
  }

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'amount': amount};
}

@ZorphyEntity(principalKey: #id)
abstract class $Host {
  String get id;
  PriceWire get price;
}
''';

void main() {
  late String output;

  setUpAll(() async {
    final tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
    try {
      File('${tempDir.path}/nodes.dart').writeAsStringSync(_fixture);
      final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
      final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
      await zorphyBuilder(BuilderOptions.empty).build(buildStep);
      output = buildStep.written['lib/nodes.zorphy.dart']!;
    } finally {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    }
  });

  group('a wire type outside the hierarchy round-trips through the patch '
      '(#1182)', () {
    test('fromWire decodes the field through Wire.fromWire', () {
      final source = flatSource(output);
      // The boundary codec already routes it (the #1035 fix): the fixture is
      // a valid wire type and the divergence below is patch-only.
      expect(source, contains('PriceWire.fromWire( map_price'));
      expect(
        source,
        contains(
          'PriceWire.fromWire( map, mode: mode, maxDepth: maxDepth, '
          'depth: (depth) + 1, ).fold<PriceWire?>(',
        ),
      );
      expect(
        source,
        isNot(contains('ZorphyPatchWire.as<PriceWire>(')),
        reason: 'the patch must not read a wire map as an atomic instance',
      );
    });

    test('toWire encodes the field through Wire.toWire', () {
      expect(
        flatSource(output),
        contains("wire['price'] = this.price.valueOrNull?.toWire();"),
        reason:
            'a wire-type patch field encodes as its wire map, not the '
            'live object',
      );
    });
  });
}
