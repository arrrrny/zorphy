// arrrrny/zorphy#1272: an `@ZorphyIntent` field may reference an IMPORTED
// `@ZorphyValue` / `@ZorphyUnion` (another library, another package) and
// round-trip through the generated wire codec.
//
// The fixture is built in dependency order with the REAL shared-part builder:
// the contract library (value + union) is generated and written to disk first,
// then the intent library that imports it is resolved and generated. Before the
// fix the intent resolve failed with ZORPHY_E004 on every imported field.
//
// The runnable probe asserts, in strict mode:
//   - `toWire` writes each imported value through its own `toWire` (maps, not
//     raw objects) and `jsonEncode` survives;
//   - `fromWire` decodes each one back through its own codec (bare, nullable,
//     `List`, `Map` value and union);
//   - `intentDigest()` is deterministic across equal intents and across the
//     wire round trip;
//   - a corrupt nested value is a `BoundaryErr` re-pathed under the field.

@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

Future<String> _buildPart(
  Directory dir,
  String filePath, {
  String package = 'test_pkg',
  String? assetPath,
}) async {
  final LibraryElement root = await resolveSharedPartRoot(dir.path, filePath);
  final input = AssetId(package, assetPath ?? 'lib/$filePath');
  final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
    input.path: 'd1',
  }, inputId: input);
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

/// The contract library: a `@ZorphyValue` and a `@ZorphyUnion` the intent
/// imports. Both are ordinary generated wire types of their own library.
const _contractSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyValue()
abstract class $SellerKey {
  String get id;
  int get revision;
}

@ZorphyUnion()
abstract class $PaymentMethod {
  factory $PaymentMethod.card(String pan) = $CardPayment;
  factory $PaymentMethod.cash() = $CashPayment;
}

class $CardPayment implements $PaymentMethod {
  final String pan;
  const $CardPayment(this.pan);
}

class $CashPayment implements $PaymentMethod {
  const $CashPayment();
}
''';

/// The consumer: an intent in another library carrying imported values in
/// every payload position the codec classifies (bare, nullable, list element,
/// map value, union root).
String _intentSource(String contractImport) =>
    '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import '$contractImport';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$CheckoutIntent {
  SellerKey get seller;
  SellerKey? get maybeSeller;
  List<SellerKey> get sellers;
  Map<String, SellerKey> get sellerByRegion;
  PaymentMethod get payment;
}
''';

String _program(String contractImport) =>
    r'''
import 'dart:convert';

import 'package:zorphy_annotation/zorphy_annotation.dart';

import '<CONTRACT>';
import 'intents.dart';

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
  final card = CheckoutIntent(
    seller: SellerKey.fromTrusted(id: 's-1', revision: 2),
    maybeSeller: SellerKey.fromTrusted(id: 's-2', revision: 3),
    sellers: [
      SellerKey.fromTrusted(id: 's-3', revision: 4),
      SellerKey.fromTrusted(id: 's-4', revision: 5),
    ],
    sellerByRegion: {
      'eu': SellerKey.fromTrusted(id: 's-5', revision: 6),
    },
    payment: PaymentMethod.card('4111'),
  );

  final cash = CheckoutIntent(
    seller: SellerKey.fromTrusted(id: 's-1', revision: 2),
    sellers: const [],
    sellerByRegion: const {},
    payment: PaymentMethod.cash(),
  );

  _check('encode', () {
    final wire = card.toWire();
    if (wire['seller'] is! Map) {
      throw StateError('seller is not a wire map: ${wire['seller']}');
    }
    if (wire['maybeSeller'] is! Map) {
      throw StateError('maybeSeller is not a wire map: ${wire['maybeSeller']}');
    }
    if ((wire['sellers'] as List).first is! Map) {
      throw StateError('sellers element is not a wire map: ${wire['sellers']}');
    }
    if ((wire['sellerByRegion'] as Map)['eu'] is! Map) {
      throw StateError('map value is not a wire map: ${wire['sellerByRegion']}');
    }
    if (wire['payment'] is! Map) {
      throw StateError('payment is not a wire map: ${wire['payment']}');
    }
    // The JSON hop a durable outbox takes must survive.
    jsonEncode(wire);
    jsonEncode(cash.toWire());
    print('COVERAGE:encode:imported intent value');
  });

  _check('round trip', () {
    final back = CheckoutIntent.fromWire(
      jsonDecode(jsonEncode(card.toWire())) as Map<String, Object?>,
      mode: ZorphyWireMode.strict,
    );
    if (!back.isOk) {
      throw StateError('decode failed: ${back.getOrThrow()}');
    }
    final value = back.valueOrNull!;
    if (value.seller.id != 's-1' || value.seller.revision != 2) {
      throw StateError('seller wrong: ${value.seller}');
    }
    if (value.maybeSeller?.id != 's-2') {
      throw StateError('maybeSeller wrong: ${value.maybeSeller}');
    }
    if (value.sellers.map((s) => s.id).join(',') != 's-3,s-4') {
      throw StateError('sellers wrong: ${value.sellers}');
    }
    if (value.sellerByRegion['eu']?.revision != 6) {
      throw StateError('sellerByRegion wrong: ${value.sellerByRegion}');
    }
    final payment = value.payment;
    if (payment is! CardPayment || payment.pan != '4111') {
      throw StateError('payment wrong: $payment');
    }
    print('COVERAGE:round trip:imported intent value');
  });

  _check('nullable absent', () {
    final back = CheckoutIntent.fromWire(
      jsonDecode(jsonEncode(cash.toWire())) as Map<String, Object?>,
      mode: ZorphyWireMode.strict,
    );
    if (!back.isOk) {
      throw StateError('decode failed: ${back.getOrThrow()}');
    }
    if (back.valueOrNull!.maybeSeller != null) {
      throw StateError('maybeSeller should be null');
    }
    if (back.valueOrNull!.payment is! CashPayment) {
      throw StateError('payment wrong: ${back.valueOrNull!.payment}');
    }
    print('COVERAGE:nullable absent:imported intent value');
  });

  _check('digest', () {
    final again = CheckoutIntent(
      seller: SellerKey.fromTrusted(id: 's-1', revision: 2),
      maybeSeller: SellerKey.fromTrusted(id: 's-2', revision: 3),
      sellers: [
        SellerKey.fromTrusted(id: 's-3', revision: 4),
        SellerKey.fromTrusted(id: 's-4', revision: 5),
      ],
      sellerByRegion: {
        'eu': SellerKey.fromTrusted(id: 's-5', revision: 6),
      },
      payment: PaymentMethod.card('4111'),
    );
    if (card.intentDigest() != again.intentDigest()) {
      throw StateError('digest is not deterministic across equal intents');
    }
    final back = CheckoutIntent.fromWire(card.toWire(), mode: ZorphyWireMode.strict).valueOrNull!;
    if (back.intentDigest() != card.intentDigest()) {
      throw StateError('digest changed across the wire round trip');
    }
    print('COVERAGE:digest:imported intent value');
  });

  _check('strict corrupt', () {
    final wire = Map<String, Object?>.of(card.toWire())
      ..['seller'] = {'id': 1, 'revision': 2};
    final back = CheckoutIntent.fromWire(wire, mode: ZorphyWireMode.strict);
    if (back.isOk) {
      throw StateError('a corrupt nested value was accepted');
    }
    if (back is! BoundaryErr<CheckoutIntent>) {
      throw StateError('expected a BoundaryErr, got $back');
    }
    final paths = back.violations.map((v) => v.path).join(',');
    if (!paths.contains('/seller')) {
      throw StateError('violation not re-pathed under the field: $paths');
    }
    print('COVERAGE:strict corrupt:imported intent value');
  });

  if (_failed == 0) print('ALL IMPORTED INTENT VALUE CHECKS PASSED');
}
'''
        .replaceAll('<CONTRACT>', contractImport);

/// Writes a package config beside the fixture so `contract_pkg` is a REAL
/// foreign package: the host's resolved packages with absolute roots, plus the
/// contract package pointing into the fixture.
void _writeForeignPackageConfig(Directory dir, Directory contractPkg) {
  final host = File('.dart_tool/package_config.json').absolute;
  final json = jsonDecode(host.readAsStringSync()) as Map<String, Object?>;
  final base = host.parent.uri;
  final packages = <Map<String, Object?>>[
    for (final entry in (json['packages'] as List).cast<Map<String, Object?>>())
      {
        ...entry,
        'rootUri': base.resolve(entry['rootUri'] as String).toString(),
      },
    {
      'name': 'contract_pkg',
      'rootUri': contractPkg.uri.toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.13',
    },
  ];
  final target = File('${dir.path}/.dart_tool/package_config.json');
  target.parent.createSync(recursive: true);
  target.writeAsStringSync(
    jsonEncode({'configVersion': 2, 'packages': packages}),
  );
}

Future<Directory> buildFixture({bool foreign = false}) async {
  final root = Directory('test/.issue1272_imported_tmp').absolute
    ..createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  final contractDir = foreign
      ? (Directory('${dir.path}/contract_pkg/lib')..createSync(recursive: true))
      : dir;
  final contractFile = File('${contractDir.path}/contract.dart')
    ..writeAsStringSync(_contractSource);
  if (foreign) {
    _writeForeignPackageConfig(dir, Directory('${dir.path}/contract_pkg'));
  }
  final contractPart = await _buildPart(
    dir,
    foreign ? 'contract_pkg/lib/contract.dart' : 'contract.dart',
    package: foreign ? 'contract_pkg' : 'test_pkg',
    assetPath: 'lib/contract.dart',
  );
  File('${contractDir.path}/contract.zorphy.dart')
      .writeAsStringSync(contractPart);
  expect(contractFile.existsSync(), isTrue);

  final contractImport = foreign
      ? 'package:contract_pkg/contract.dart'
      : 'contract.dart';
  File('${dir.path}/intents.dart')
      .writeAsStringSync(_intentSource(contractImport));
  final intentsPart = await _buildPart(dir, 'intents.dart');
  File('${dir.path}/intents.zorphy.dart').writeAsStringSync(intentsPart);
  return dir;
}

String runProgram(Directory dir, {bool foreign = false}) {
  final contractImport = foreign
      ? 'package:contract_pkg/contract.dart'
      : 'contract.dart';
  final file = File('${dir.path}/main.dart')
    ..writeAsStringSync(_program(contractImport));
  final result = Process.runSync(
    Platform.resolvedExecutable,
    ['run', file.path],
    stdoutEncoding: const SystemEncoding(),
    stderrEncoding: const SystemEncoding(),
  );
  return '${result.stdout}\n${result.stderr}';
}

void _expectChecks(String output) {
  expect(output, contains('encode: OK'), reason: 'output:\n$output');
  expect(output, contains('round trip: OK'), reason: 'output:\n$output');
  expect(output, contains('nullable absent: OK'), reason: 'output:\n$output');
  expect(output, contains('digest: OK'), reason: 'output:\n$output');
  expect(output, contains('strict corrupt: OK'), reason: 'output:\n$output');
  expect(
    output,
    contains('ALL IMPORTED INTENT VALUE CHECKS PASSED'),
    reason: 'output:\n$output',
  );
}

void main() {
  test('an intent carries imported @ZorphyValue/@ZorphyUnion fields', () async {
    final dir = await buildFixture();
    _expectChecks(runProgram(dir));
  });

  test('the same fields work from a foreign package', () async {
    final dir = await buildFixture(foreign: true);
    _expectChecks(runProgram(dir, foreign: true));
  });
}
