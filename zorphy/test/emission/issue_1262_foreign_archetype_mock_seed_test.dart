// Regression for arrrrny/zorphy#1262: a field typed with a Zorphy archetype
// generated in ANOTHER package could not be seeded, even though that package
// ships the type's `<Type>MockData`.
//
// `_contractSeedType` resolves a bare `$` contract, a contract of this run
// (`_knownContracts`) and a registered interface (`_interfaceContracts`) only.
// A concrete archetype class imported from another package is none of them, so
// the entity's `MockData.single()` threw
//
//   Unsupported operation: WalletMockData has no seedable value:
//     balance is ZfaMoney, which this emitter cannot seed
//
// even though `ZfaMoneyMockData` is importable wherever `ZfaMoney` is.
//
// The fixture mirrors that shape with its OWN package config: `money` is a real
// package, so the builder's same-package closure leaves it out exactly as it
// leaves out `zuraffa_core` in the reported reproduction. The fixture drives
// the REAL `zorphyBuilder` through `test/support/shared_part_builder_harness.dart`
// (the wiring `foreignMockContracts` depends on lives in
// `shared_part_builder.dart`), and the composed part is then RUN, because the
// defect is only visible at runtime.

@Timeout(Duration(minutes: 4))
library;

import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

const _moneySource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $ZfaMoney {
  int get amountMinor;
}

final class ZfaMoney implements $ZfaMoney {
  @override
  final int amountMinor;
  const ZfaMoney(this.amountMinor);
}

final class ZfaMoneyMockData {
  ZfaMoneyMockData._();

  static ZfaMoney single({int seed = 0, int depth = 0}) =>
      ZfaMoney(seed + 1000);

  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) =>
      single(seed: seed, depth: depth);
}

/// Not a Zorphy archetype: its `PlainMockData` must never be registered.
final class Plain {}

final class PlainMockData {
  PlainMockData._();

  static Plain single({int seed = 0, int depth = 0}) => Plain();
}
''';

const _walletTemplate = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

__IMPORT__

part 'wallet.zorphy.dart';

@ZorphyValue()
abstract class $Wallet {
  ZfaMoney get balance;

  Plain? get plain;
}
''';

/// Builds the fixture, drives the real builder and writes the runnable
/// program; [walletImport] is the wallet library's import of the foreign
/// package, so a test can hide a name with a `show` combinator.
Future<({Directory dir, String part})> _buildFixture({
  String walletImport = "import 'package:money/money.dart';",
}) async {
  final root = Directory('test/.issue_1262_tmp').absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  Directory('${dir.path}/money/lib').createSync(recursive: true);
  File('${dir.path}/money/lib/money.dart').writeAsStringSync(_moneySource);

  // zorphy's own package config plus the fixture-local `money` package. The
  // copied entries are made absolute first: they are written relative to the
  // original `.dart_tool`, and this file lives in a temp directory.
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

  File(
    '${dir.path}/wallet.dart',
  ).writeAsStringSync(_walletTemplate.replaceFirst('__IMPORT__', walletImport));

  final wallet = await resolveSharedPartRoot(dir.path, 'wallet.dart');
  final buildStep = CapturingBuildStep(SingleLibraryResolver(wallet), {
    'lib/nodes.dart': 'd1',
  }, inputId: AssetId('test_pkg', 'lib/wallet.dart'));
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  final part = buildStep.written.values.single;

  // The builder's output already carries its `part of` header.
  File('${dir.path}/wallet.zorphy.dart').writeAsStringSync(part);
  File('${dir.path}/program.dart').writeAsStringSync('''
import 'wallet.dart';

void main() {
  final wallet = WalletMockData.single(seed: 3);
  print('balance=\${wallet.balance.amountMinor}');
}
''');
  return (dir: dir, part: part);
}

/// Runs the composed program and asserts it seeded through the foreign
/// MockData.
void _expectSeeded(({Directory dir, String part}) fixture) {
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    'program.dart',
  ], workingDirectory: fixture.dir.path);
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  expect(
    output,
    isNot(contains('has no seedable value')),
    reason: 'the reported symptom: a foreign archetype is unseedable',
  );
  expect(output, contains('balance=1003'));
  expect(fixture.part, contains('ZfaMoneyMockData.single('));
  expect(fixture.part, isNot(contains('PlainMockData')));
}

void main() {
  test('a foreign archetype field seeds through its MockData', () async {
    _expectSeeded(await _buildFixture());
  });

  test('a hidden contract still seeds when its MockData is visible', () async {
    // `show` hides `$ZfaMoney` but exposes the generated class and its
    // MockData: the archetype proof falls back to the MockData's own library.
    _expectSeeded(
      await _buildFixture(
        walletImport:
            "import 'package:money/money.dart' "
            'show ZfaMoney, ZfaMoneyMockData, Plain, PlainMockData;',
      ),
    );
  });
}
