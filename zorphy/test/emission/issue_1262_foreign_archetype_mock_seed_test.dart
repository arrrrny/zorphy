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
// The fixture mirrors that shape: `money.dart` declares the archetype and its
// MockData, `wallet.dart` imports it, and the hierarchy is resolved from
// `wallet.dart` ALONE — so the money library is as foreign to the run as
// `zuraffa_core` is in the reported reproduction. The composed part is then
// RUN, because the defect is only visible at runtime.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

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

/// Resolves the fixture, composes the wallet part and writes the runnable
/// program.
///
/// [walletImport] is the wallet library's import of the foreign library, so a
/// test can hide a name with a `show` combinator. [includeMoney] resolves the
/// money library into the SAME hierarchy, which stands for an archetype of
/// this run instead of a foreign one.
Future<({Directory dir, PolymorphicIr ir, LibraryElement wallet, String part})>
_composeFixture({
  String walletImport = "import 'money.dart';",
  bool includeMoney = false,
}) async {
  final root = Directory('example/.dart_tool').absolute;
  root.createSync(recursive: true);
  final dir = root.createTempSync('issue_1262_fixture_');
  addTearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });
  final moneyPath = '${dir.path}/money.dart';
  final walletPath = '${dir.path}/wallet.dart';
  File(moneyPath).writeAsStringSync(_moneySource);
  File(
    walletPath,
  ).writeAsStringSync(_walletTemplate.replaceFirst('__IMPORT__', walletImport));

  final collection = AnalysisContextCollection(includedPaths: [dir.path]);
  Future<LibraryElement> resolve(String path) async =>
      ((await collection
                  .contextFor(path)
                  .currentSession
                  .getResolvedLibrary(path)
              as ResolvedLibraryResult)
          .element);
  final wallet = await resolve(walletPath);
  final money = await resolve(moneyPath);
  final ir = HierarchyResolver.resolveLibraries([
    wallet,
    if (includeMoney) money,
  ]);
  final part = _composeLocal(ir, wallet);
  await collection.dispose();

  File('${dir.path}/wallet.zorphy.dart')
      .writeAsStringSync("part of 'wallet.dart';\n\n$part");
  File('${dir.path}/program.dart').writeAsStringSync('''
import 'wallet.dart';

void main() {
  final wallet = WalletMockData.single(seed: 3);
  print('balance=\${wallet.balance.amountMinor}');
}
''');
  return (dir: dir, ir: ir, wallet: wallet, part: part);
}

/// The composed part body for [library], mirroring
/// `_ZorphySharedPartBuilder.build`: scope the top-level surfaces to the nodes
/// the library declares, and register the foreign archetypes its fields name.
String _composeLocal(PolymorphicIr ir, LibraryElement library) {
  final prefix = '${library.uri}#';
  bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
  final localRoots = <ZorphyNodeIr>[];
  for (final root in ir.roots) {
    void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
      if (isLocal(node) && (parent == null || !isLocal(parent))) {
        localRoots.add(node);
      }
      for (final child in node.directSubTypes) {
        collect(child, node);
      }
    }

    collect(root, null);
  }
  final localNames = <String>{
    for (final node in ir.nodes.values)
      if (isLocal(node)) node.qualifiedName,
  };
  final localIr = PolymorphicIr(
    nodes: ir.nodes,
    roots: localRoots,
    diagnostics: ir.diagnostics,
  );
  return const ArchetypeComposer().compose(
    localIr,
    onlyNodeQualNames: localNames,
    foreignMockContracts: foreignMockContracts(library, localIr),
  );
}

/// Runs the composed program and asserts it seeded through the foreign
/// MockData.
void _expectSeeded(
  ({Directory dir, PolymorphicIr ir, LibraryElement wallet, String part}) f,
) {
  final result = Process.runSync(Platform.resolvedExecutable, [
    'run',
    '${f.dir.path}/program.dart',
  ], workingDirectory: 'example');
  final output = '${result.stdout}\n${result.stderr}';
  expect(result.exitCode, 0, reason: 'the composed program failed:\n$output');
  expect(
    output,
    isNot(contains('has no seedable value')),
    reason: 'the reported symptom: a foreign archetype is unseedable',
  );
  expect(output, contains('balance=1003'));
  expect(f.part, contains('ZfaMoneyMockData.single('));
  expect(f.part, isNot(contains('PlainMockData')));
}

void main() {
  test('a foreign archetype field seeds through its MockData', () async {
    _expectSeeded(await _composeFixture());
  });

  test('a hidden contract still seeds when its MockData is visible', () async {
    // `show` hides `$ZfaMoney` but exposes the generated class and its
    // MockData: the archetype proof falls back to the MockData's own library.
    _expectSeeded(
      await _composeFixture(
        walletImport:
            "import 'money.dart' "
            'show ZfaMoney, ZfaMoneyMockData, Plain, PlainMockData;',
      ),
    );
  });

  test('an archetype of this run is not registered as foreign', () async {
    // With the money library resolved into the same hierarchy, ZfaMoney is a
    // contract of this run: the foreign set must stay empty (it is already
    // seeded through `_knownContracts`).
    final fixture = await _composeFixture(includeMoney: true);
    expect(foreignMockContracts(fixture.wallet, fixture.ir), isEmpty);
  });
}
