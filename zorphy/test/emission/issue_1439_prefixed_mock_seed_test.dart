// Regression for arrrrny/zorphy#1439: `foreignMockContracts` resolved a
// field's foreign archetype with a BARE `scope.lookup(name)`, so a contract
// imported under an import prefix (`import 'package:money/money.dart' as p;`
// used as `p.ZfaMoney`) was missed — the mock seed was not registered and the
// generated part emitted a stub/`has no seedable value` instead of seeding
// through `p.ZfaMoneyMockData`.
//
// The fixture mirrors issue #1262's with the import prefixed, and drives the
// REAL builder and RUNS the composed program, because the defect is only
// visible at runtime (the generated part must reference the prefixed
// `p.ZfaMoneyMockData`).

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
''';

const _walletTemplate = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

__IMPORT__

part 'wallet.zorphy.dart';

@ZorphyValue()
abstract class $Wallet {
  p.ZfaMoney get balance;
}
''';

/// Builds the fixture with a PREFIXED import of the foreign package, drives
/// the real builder, writes the runnable program and runs it.
Future<({Directory dir, String part})> _buildFixture({
  required String walletImport,
  required String fieldType,
}) async {
  final root = Directory('test/.issue_1439_tmp').absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  Directory('${dir.path}/money/lib').createSync(recursive: true);
  File('${dir.path}/money/lib/money.dart').writeAsStringSync(_moneySource);

  // zorphy's own package config plus the fixture-local `money` package; the
  // copied entries are made absolute (they are relative to the original
  // `.dart_tool`, and this file lives in a temp directory).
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

  File('${dir.path}/wallet.dart').writeAsStringSync(
    _walletTemplate
        .replaceFirst('__IMPORT__', walletImport)
        .replaceAll('p.ZfaMoney', fieldType),
  );

  final wallet = await resolveSharedPartRoot(dir.path, 'wallet.dart');
  final buildStep = CapturingBuildStep(SingleLibraryResolver(wallet), {
    'lib/wallet.dart': 'd1',
  }, inputId: AssetId('test_pkg', 'lib/wallet.dart'));
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  final part = buildStep.written.values.single;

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

void _expectSeeded(
  ({Directory dir, String part}) fixture,
  String expectedReference,
) {
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    'program.dart',
  ], workingDirectory: fixture.dir.path);
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  expect(output, contains('balance=1003'));
  expect(
    fixture.part,
    contains(expectedReference),
    reason: 'the generated part must seed through the prefixed MockData',
  );
  expect(fixture.part, isNot(contains('has no seedable value')));
}

void main() {
  test(
    'a prefixed foreign archetype seeds through its prefixed MockData',
    () async {
      final fixture = await _buildFixture(
        walletImport: "import 'package:money/money.dart' as p;",
        fieldType: 'p.ZfaMoney',
      );
      _expectSeeded(fixture, 'p.ZfaMoneyMockData.single(');
    },
  );
}
