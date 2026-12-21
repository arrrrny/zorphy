// Shared fixture for arrrrny/zorphy#1238: a union root that delegates its wire
// contract to a directly implemented interface, the GraphQL shape
// zuraffa_codegen emits (`<Union>GraphqlWire`, whose static `fromWire`
// dispatches on `__typename`).
//
// The two libraries are built in dependency order with the REAL shared-part
// builder, so `Price` exists on disk when the entity that carries it is
// resolved. A consumer writes [unionInterfaceProgram] into the directory and
// runs it with [runUnionInterfaceProgram].

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import 'shared_part_builder_harness.dart';

Future<String> _buildPart(Directory dir, String fileName) async {
  final LibraryElement root = await resolveSharedPartRoot(dir.path, fileName);
  final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
    'lib/$fileName': 'd1',
  }, inputId: AssetId('test_pkg', 'lib/$fileName'));
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

/// The GraphQL union library: a sealed union root implementing the wire
/// interface whose static `fromWire` is the `__typename` adapter.
const _unionSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'price.zorphy.dart';

@ZorphyUnion()
abstract class $Price implements PriceGraphqlWire {
  factory $Price.range(int min, int max) = $PriceRange;
  factory $Price.single(int amount) = $PriceSingle;
}

class $PriceRange implements $Price {
  final int min;
  final int max;
  const $PriceRange(this.min, this.max);

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'min': min, 'max': max};
}

class $PriceSingle implements $Price {
  final int amount;
  const $PriceSingle(this.amount);

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'amount': amount};
}

abstract interface class PriceGraphqlWire {
  static ZorphyBoundaryResult<PriceGraphqlWire> fromWire(
    Map<String, Object?> wire, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => decodePriceFromGraphqlWire(
    wire,
    mode: mode,
    depth: depth,
    maxDepth: maxDepth,
  );

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}

/// Implements the interface without being a [Price]: the interface codec is
/// only DECLARED to return the interface, so a tolerant decode must record a
/// violation for this answer instead of throwing a `TypeError` on the cast
/// back to the field's sealed type.
class RogueWire implements PriceGraphqlWire {
  const RogueWire();

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      const {'rogue': true};
}

// Declared at the INTERFACE's type, not Price: the interface codec is only
// promised to answer an implementor, which is exactly what the rogue case
// below exercises.
ZorphyBoundaryResult<PriceGraphqlWire> decodePriceFromGraphqlWire(
  Map<String, Object?> wire, {
  ZorphyWireMode mode = ZorphyWireMode.tolerant,
  int depth = 0,
  int maxDepth = 64,
}) {
  final typename = wire['__typename'];
  if (typename == null) {
    return Price.fromWire(wire, mode: mode, depth: depth, maxDepth: maxDepth);
  }
  final memberWire = Map<String, Object?>.of(wire)..remove('__typename');
  switch (typename) {
    case 'Rogue':
      return BoundaryOk<PriceGraphqlWire>(const RogueWire());
    case 'Range':
      return PriceRange.fromWire(
        memberWire,
        mode: mode,
        depth: depth + 1,
        maxDepth: maxDepth,
      ).fold(
        (value) => BoundaryOk<Price>(value),
        (error) => BoundaryErr<Price>(
          targetType: 'Price',
          violations: error.violations,
        ),
      );
    case 'Single':
      return PriceSingle.fromWire(
        memberWire,
        mode: mode,
        depth: depth + 1,
        maxDepth: maxDepth,
      ).fold(
        (value) => BoundaryOk<Price>(value),
        (error) => BoundaryErr<Price>(
          targetType: 'Price',
          violations: error.violations,
        ),
      );
    default:
      return BoundaryErr<Price>(
        targetType: 'Price',
        violations: <FieldViolation>[
          FieldViolation(
            path: '/__typename',
            expected: 'a known member of Price',
            actual: '$typename',
          ),
        ],
      );
  }
}
''';

/// The consumer entity: a union-typed field, an interface-typed field (the
/// shape zuraffa_codegen emits today), and a plain nested wire type that must
/// keep zorphy#1035 routing.
const _entitySource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'price.dart';

part 'doc.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Doc {
  String get id;
  Price get price;
  PriceGraphqlWire get wirePrice;
  Wire? get wire;
  List<Price> get prices;
  Map<String, Price> get priceByKey;
}

class Wire {
  final String label;
  const Wire(this.label);

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'label': label};

  static ZorphyBoundaryResult<Wire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => BoundaryOk<Wire>(Wire('${raw['label']}'));
}
''';

/// The runnable probe: one check per consumption path, each printing its
/// `COVERAGE:<path>:union interface` line only after its assertions pass.
///
/// The terminal marker prints only when every check passed, so a matrix group
/// can treat its absence as a failure.
const _program = r'''
import 'doc.dart';
import 'price.dart';

var _failed = 0;

void _check(String name, void Function() body) {
  try {
    body();
    print('$name: OK');
  } catch (error) {
    _failed++;
    print('$name: FAIL: $error');
  }
}

void main() {
  _check('decode', () {
    final decoded = Doc.fromWire({
      'id': 'd1',
      'price': {'__typename': 'Single', 'amount': 7},
      'wirePrice': {'__typename': 'Range', 'min': 1, 'max': 3},
      'wire': {'label': 'plain'},
      'prices': [
        {'__typename': 'Single', 'amount': 1},
        {'__typename': 'Range', 'min': 2, 'max': 3},
      ],
      'priceByKey': {
        'a': {'__typename': 'Range', 'min': 4, 'max': 5},
      },
    });
    if (!decoded.isOk) {
      throw StateError('decode failed: ${decoded.getOrThrow()}');
    }
    final doc = decoded.valueOrNull!;
    // The union field is assignable to the sealed root with no cast.
    final Price price = doc.price;
    final PriceGraphqlWire wirePrice = doc.wirePrice;
    if (price is! PriceSingle || price.amount != 7) {
      throw StateError('price decoded wrong: $price');
    }
    if (wirePrice is! PriceRange) {
      throw StateError('wirePrice decoded wrong: $wirePrice');
    }
    // A plain nested wire type still routes through its own fromWire.
    if (doc.wire?.label != 'plain') {
      throw StateError('nested wire decoded wrong: ${doc.wire}');
    }
    // The collection legs decode each element through the interface codec.
    if (doc.prices.length != 2 ||
        doc.prices[0] is! PriceSingle ||
        doc.prices[1] is! PriceRange) {
      throw StateError('prices decoded wrong: ${doc.prices}');
    }
    if (doc.priceByKey['a'] is! PriceRange) {
      throw StateError('priceByKey decoded wrong: ${doc.priceByKey}');
    }
    print('COVERAGE:boundary:union interface');
  });

  _check('rogue', () {
    // The interface codec answers with an implementor that is NOT the field's
    // sealed type: a tolerant decode records a violation, never a TypeError.
    final decoded = Doc.fromWire({
      'id': 'd2',
      'price': {'__typename': 'Rogue'},
      'wirePrice': {'__typename': 'Range', 'min': 1, 'max': 3},
      'prices': const [],
      'priceByKey': const {},
    });
    if (decoded.isOk) {
      throw StateError('a rogue implementor was accepted');
    }
    try {
      decoded.getOrThrow();
      throw StateError('expected a BoundaryErr');
    } on StateError {
      // The recorded violation, as intended.
    }
    print('COVERAGE:boundary rogue:union interface');
  });

  _check('patch', () {
    final decoded = DocPatch.fromWire({
      'price': {'__typename': 'Range', 'min': 2, 'max': 4},
    });
    if (!decoded.isOk) {
      throw StateError('patch failed: ${decoded.getOrThrow()}');
    }
    final Price patched = decoded.valueOrNull!.price.valueOrNull!;
    if (patched is! PriceRange || patched.min != 2) {
      throw StateError('patch price wrong: $patched');
    }
    print('COVERAGE:patch:union interface');
  });

  _check('patch collections', () {
    final decoded = DocPatch.fromWire({
      'prices': [
        {'__typename': 'Range', 'min': 5, 'max': 6},
      ],
      'priceByKey': {
        'b': {'__typename': 'Single', 'amount': 8},
      },
    });
    if (!decoded.isOk) {
      throw StateError('patch collections failed: ${decoded.getOrThrow()}');
    }
    final patch = decoded.valueOrNull!;
    final prices = patch.prices.valueOrNull;
    if (prices == null || prices.length != 1 || prices.single is! PriceRange) {
      throw StateError('patched prices wrong: $prices');
    }
    final byKey = patch.priceByKey.valueOrNull;
    if (byKey == null || byKey['b'] is! PriceSingle) {
      throw StateError('patched priceByKey wrong: $byKey');
    }
    print('COVERAGE:patch collections:union interface');
  });

  _check('patch rogue', () {
    final decoded = DocPatch.fromWire({
      'price': {'__typename': 'Rogue'},
    });
    if (decoded.isOk) {
      throw StateError('the patch accepted a rogue implementor');
    }
    try {
      decoded.getOrThrow();
      throw StateError('expected a BoundaryErr');
    } on StateError {
      // The recorded violation, as intended.
    }
    print('COVERAGE:patch rogue:union interface');
  });

  _check('mock', () {
    final mock = DocMockData.single(seed: 1);
    if (mock.price is! Price) throw StateError('price: ${mock.price}');
    if (mock.wirePrice is! PriceGraphqlWire) {
      throw StateError('wirePrice: ${mock.wirePrice}');
    }
    print('COVERAGE:mock:union interface');
  });

  if (_failed == 0) print('ALL UNION INTERFACE CHECKS PASSED');
}
''';

/// Builds a fresh fixture directory with both generated parts on disk.
Future<Directory> buildUnionInterfaceFixture() async {
  final root = Directory('test/.issue1238_union_tmp').absolute
    ..createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  File('${dir.path}/price.dart').writeAsStringSync(_unionSource);
  // First the union, while its own part does not exist yet.
  final unionPart = await _buildPart(dir, 'price.dart');
  File('${dir.path}/price.zorphy.dart').writeAsStringSync(unionPart);

  File('${dir.path}/doc.dart').writeAsStringSync(_entitySource);
  final docPart = await _buildPart(dir, 'doc.dart');
  File('${dir.path}/doc.zorphy.dart').writeAsStringSync(docPart);
  return dir;
}

/// Writes the probe into [dir] and runs it, returning its combined output.
String runUnionInterfaceProgram(Directory dir) {
  final file = File('${dir.path}/main.dart')..writeAsStringSync(_program);
  final result = Process.runSync(
    Platform.resolvedExecutable,
    ['run', file.path],
    stdoutEncoding: const SystemEncoding(),
    stderrEncoding: const SystemEncoding(),
  );
  return '${result.stdout}\n${result.stderr}';
}
