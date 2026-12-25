// Regression for arrrrny/zorphy#1357: a field spelled with a FOREIGN entity's
// `$` spec was classified as a scalar by the boundary codec, so its emitted
// `fromWire` decoded it with a plain `_boundaryAs` cast that rejects the wire
// map — the fetch checkpoint's foreign `$ScrapeTarget` field failed to decode
// with a FieldViolation under the field pointer.
//
// The fixture mirrors that shape: `money` is a real built package holding a
// value (`ZfaMoney`) and an entity (`ForeignEnt`), and `wallet.dart` is a
// hierarchy whose leaf carries each spelling. Before the fix, the `$ForeignEnt`
// field decoded through a plain cast and the round trip below failed; after it,
// the field decodes through `ForeignEnt.fromWire` and round-trips.
//
// Driven through the REAL builder (test/support/shared_part_builder_harness.dart)
// with a fixture-local package config, then executed, because the defect is
// only visible in the emitted + run codec.

@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

const _moneySource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'money.zorphy.dart';

@ZorphyValue()
abstract class $ZfaMoney {
  int get amountMinor;
}

@ZorphyEntity(principalKey: #id)
abstract class $ForeignEnt {
  String get id;
}
''';

const _walletTemplate = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:money/money.dart';

part 'wallet.zorphy.dart';

@ZorphyEntity(principalKey: #rootKey)
abstract class $WalletRoot {
  String get rootKey;
}

@ZorphyEntity(principalKey: #rootKey)
abstract class $WalletLeaf implements $WalletRoot {
  @override
  String get rootKey;
  ZfaMoney get moneyClean;
  $ZfaMoney get moneySpec;
  ForeignEnt get entClean;
  $ForeignEnt get entSpec;
}
''';

const _program = r'''
import 'dart:convert';
import 'dart:io';

import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:money/money.dart';
import 'wallet.dart';

void main() {
  final ent = ForeignEnt.fromTrusted(id: 'e-1');
  final money = ZfaMoney.fromTrusted(amountMinor: 100);
  final leaf = WalletLeaf.fromTrusted(
    rootKey: 'r1',
    moneyClean: money,
    moneySpec: money,
    entClean: ent,
    entSpec: ent,
  );
  final persisted =
      jsonDecode(jsonEncode(leaf.toWire())) as Map<String, Object?>;
  final result = WalletLeaf.fromWire(persisted, mode: ZorphyWireMode.strict);
  return switch (result) {
    BoundaryOk<WalletLeaf>(:final value) when value == leaf =>
      stdout.writeln('ROUNDTRIP_OK'),
    BoundaryOk<WalletLeaf>(:final value) => {
        stdout.writeln('ROUNDTRIP_MISMATCH wire=${jsonEncode(value.toWire())}'),
        exit(1),
      },
    BoundaryErr<WalletLeaf>(:final violations) => {
        stdout.writeln(
          'ROUNDTRIP_FAIL=${violations.map((v) => v.path).join(',')}',
        ),
        exit(1),
      },
  };
}
''';

Future<String> _buildPart(
  String dirPath,
  String fileName,
  String assetPkg,
  String assetPath,
  String source,
) async {
  File('$dirPath/$fileName').writeAsStringSync(source);
  final root = await resolveSharedPartRoot(dirPath, fileName);
  final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
    'lib/nodes.dart': 'd1',
  }, inputId: AssetId(assetPkg, assetPath));
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

Future<Directory> _buildFixture() async {
  final root = Directory('test/.issue_1357_tmp').absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });
  Directory('${dir.path}/money/lib').createSync(recursive: true);

  // zorphy's own package config plus the fixture-local `money` package.
  final configFile = File('.dart_tool/package_config.json');
  final config =
      jsonDecode(configFile.readAsStringSync()) as Map<String, Object?>;
  final base = configFile.absolute.parent.uri;
  final packages = <Map<String, Object?>>[
    for (final package
        in (config['packages'] as List).cast<Map<String, Object?>>())
      {
        ...package,
        'rootUri': base.resolve(package['rootUri']! as String).toString(),
      },
    {
      'name': 'money',
      'rootUri': Uri.directory('${dir.path}/money').toString(),
      'packageUri': 'lib/',
      'languageVersion': '3.8',
    },
  ];
  File('${dir.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({...config, 'packages': packages}));

  // Build the foreign package first so its generated part (with the real
  // boundary codecs) exists as readable source, like a published dws_contract.
  final moneyPart = await _buildPart(
    '${dir.path}/money',
    'lib/money.dart',
    'money',
    'lib/money.dart',
    _moneySource,
  );
  File('${dir.path}/money/lib/money.zorphy.dart').writeAsStringSync(moneyPart);

  // Then the library under test, importing the foreign package.
  final walletPart = await _buildPart(
    dir.path,
    'wallet.dart',
    'test_pkg',
    'lib/wallet.dart',
    _walletTemplate,
  );
  File('${dir.path}/wallet.zorphy.dart').writeAsStringSync(walletPart);
  File('${dir.path}/program.dart').writeAsStringSync(_program);
  return dir;
}

void main() {
  test(
    'a foreign entity spec field decodes through fromWire and round-trips',
    () async {
      final dir = await _buildFixture();
      final result = Process.runSync(Platform.resolvedExecutable, [
        'run',
        'program.dart',
      ], workingDirectory: dir.path);
      final output = '${result.stdout}\n${result.stderr}';
      expect(
        result.exitCode,
        0,
        reason: 'the composed program failed:\n$output',
      );
      expect(output, contains('ROUNDTRIP_OK'));
      // The emitted decode for the entity spec must call ForeignEnt.fromWire,
      // not a plain cast (the #1357 defect).
      final part = File('${dir.path}/wallet.zorphy.dart').readAsStringSync();
      expect(part, contains('ForeignEnt.fromWire('));
      expect(
        part,
        isNot(contains('_boundaryAs<ForeignEnt>')),
        reason: 'the entity spec field must not decode through a plain cast',
      );
    },
  );
}
