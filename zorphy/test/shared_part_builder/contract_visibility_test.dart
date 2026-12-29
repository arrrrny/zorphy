// Paired test for
// zorphy/lib/src/shared_part_builder/contract_visibility.dart — the
// mock-contract and node-name visibility resolution through import/export
// combinators and archetype-base identity.
//
// Both groups are exercised directly: visibleNodeNames/_nodeNameVisible must
// keep a locally declared node and drop one a `hide` combinator hides, and
// visibleMockContracts must keep a locally declared archetype's contract.
// (AGENTS.md §3.9: a source this PR adds under lib/ carries its mirrored
// asserting test.)

@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_tmp');
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void write(String name, String content) =>
      File('${tempDir.path}/$name').writeAsStringSync(content);

  Future<LibraryElement> resolve(String fileName) =>
      resolveSharedPartRoot(tempDir.path, fileName);

  Future<PolymorphicIr> irOf(LibraryElement root, String fileName) async {
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/$fileName': 'd1',
    });
    return resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
  }

  /// Resolves every [fileNames] from ONE analysis session and builds the IR
  /// over all of them, so a sibling archetype declared in a second library
  /// enters the graph (CodeRabbit finding #5: the old helper resolved only
  /// [root], so the hidden node never existed in the IR and the negative
  /// assertion passed without exercising the filter).
  Future<List<LibraryElement>> resolveAll(List<String> fileNames) =>
      resolveLibrariesFromSession(tempDir.path, fileNames);

  Future<PolymorphicIr> irOfLibraries(
    LibraryElement root,
    List<LibraryElement> libraries,
  ) async {
    final byAssetId = MultiLibraryResolver.forLibraries(libraries);
    final buildStep = CapturingBuildStep(MultiLibraryResolver(byAssetId), {
      for (final id in byAssetId.keys) id.path: 'd1',
    });
    return resolveSharedPartIrWithCacheForTest(buildStep, libraries, root);
  }

  /// Whether the IR carries a node with the given clean name (the `$` contract
  /// prefix is stripped, so 'Sibling' matches the node declared `$Sibling`).
  bool hasNode(PolymorphicIr ir, String cleanName) =>
      ir.nodes.values.any((n) => n.cleanName == cleanName);

  test(
    'visibleNodeNames keeps a local node and drops one a hide hides',
    () async {
      // sibling.dart declares the archetype; the barrel re-exports it hidden.
      write(
        'sibling.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'sibling.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $Sibling {'
            '\n'
            '  String get id;\n'
            '}\n',
      );
      write('barrel.dart', "export 'sibling.dart' hide Sibling;\n");
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'barrel.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyEntity(principalKey: #id)\n'
            r'abstract class $Holder {'
            '\n'
            '  String get id;\n'
            '  Sibling get sibling;\n'
            '}\n',
      );
      // Both libraries from ONE analysis session, joined into the IR, so
      // Sibling exists in the graph and the hide is a real filter, not a node
      // that was never there (CodeRabbit finding #5).
      final libraries = await resolveAll(['nodes.dart', 'sibling.dart']);
      final root = libraries.firstWhere(
        (l) => l.uri.pathSegments.last == 'nodes.dart',
      );
      final ir = await irOfLibraries(root, libraries);
      expect(hasNode(ir, 'Sibling'), isTrue);
      final visible = visibleNodeNames(root, ir);
      expect(visible, contains('Holder'));
      expect(visible, isNot(contains('Sibling')));
    },
  );

  test('combinatorsExpose intersects repeated show clauses', () async {
    // Two show combinators on one export: Dart intersects them, so only a
    // name in BOTH stays visible. The `||` implementation wrongly admitted
    // the union and exposed SiblingMockData (CodeRabbit finding #4).
    write(
      'target.dart',
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "part 'target.zorphy.dart';\n\n"
          '@ZorphyValue()\n'
          r'abstract class $Sibling {'
          '\n'
          '  String get id;\n'
          '}\n'
          '@ZorphyValue()\n'
          r'abstract class $SiblingMockData {'
          '\n'
          '  String get id;\n'
          '}\n',
    );
    write(
      'barrel.dart',
      "export 'target.dart' show Sibling, SiblingMockData show Sibling;\n",
    );
    write(
      'nodes.dart',
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "import 'barrel.dart';\n"
          "part 'nodes.zorphy.dart';\n\n"
          '@ZorphyEntity(principalKey: #id)\n'
          r'abstract class $Holder {'
          '\n'
          '  String get id;\n'
          '  Sibling get sibling;\n'
          '}\n',
    );
    final libraries = await resolveAll(['nodes.dart', 'target.dart']);
    final root = libraries.firstWhere(
      (l) => l.uri.pathSegments.last == 'nodes.dart',
    );
    final ir = await irOfLibraries(root, libraries);
    expect(hasNode(ir, 'Sibling'), isTrue);
    expect(hasNode(ir, 'SiblingMockData'), isTrue);
    final visible = visibleNodeNames(root, ir);
    expect(visible, contains('Holder'));
    // Sibling is in both clauses; SiblingMockData only in the first, so the
    // intersection must drop it. A union implementation would admit it.
    expect(visible, contains('Sibling'));
    expect(visible, isNot(contains('SiblingMockData')));
  });

  test(
    'visibleMockContracts keeps a locally declared archetype contract',
    () async {
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $Local {'
            '\n'
            '  String get id;\n'
            '}\n',
      );
      final root = await resolve('nodes.dart');
      final ir = await irOf(root, 'nodes.dart');
      expect(visibleMockContracts(root, ir), contains('Local'));
    },
  );

  test('visibleNodeNames drops a node shadowed by a local class', () async {
    write(
      'sibling.dart',
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "part 'sibling.zorphy.dart';\n\n"
          '@ZorphyValue()\n'
          r'abstract class $Sibling {'
          '\n'
          '  String get id;\n'
          '}\n',
    );
    write(
      'nodes.dart',
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "import 'sibling.dart';\n"
          "part 'nodes.zorphy.dart';\n\n"
          'class Sibling {\n'
          '  final String id;\n'
          '  Sibling(this.id);\n'
          '}\n\n'
          '@ZorphyEntity(principalKey: #id)\n'
          r'abstract class $Holder {'
          '\n'
          '  String get id;\n'
          '  Sibling get sibling;\n'
          '}\n',
    );
    final libraries = await resolveAll(['nodes.dart', 'sibling.dart']);
    final root = libraries.firstWhere(
      (l) => l.uri.pathSegments.last == 'nodes.dart',
    );
    final ir = await irOfLibraries(root, libraries);
    expect(hasNode(ir, 'Sibling'), isTrue);
    final visible = visibleNodeNames(root, ir);
    expect(visible, contains('Holder'));
    expect(visible, isNot(contains('Sibling')));
  });

  group('foreignMockContracts', () {
    const seedMethods = '''
  static ZfaMoney single({int seed = 0, int depth = 0}) =>
      ZfaMoney(seed + 1000);

  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) =>
      single(seed: seed, depth: depth);''';

    Future<Set<String>> foreign() async {
      final root = await resolve('nodes.dart');
      return foreignMockContracts(root, await irOf(root, 'nodes.dart'));
    }

    void writeWallet({String extra = ''}) {
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            '$extra'
            '@ZorphyValue()\n'
            r'abstract class $Wallet {'
            '\n'
            '  ZfaMoney get balance;\n'
            '}\n',
      );
    }

    test(
      'a foreign archetype concrete implementing its contract is seeded',
      () async {
        write(
          'money.dart',
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
              '\n'
              '@ZorphyValue()\n'
              r'abstract class $ZfaMoney {'
              '\n'
              '  int get amountMinor;\n'
              '}\n'
              '\n'
              r'final class ZfaMoney implements $ZfaMoney {'
              '\n'
              '  @override\n'
              '  final int amountMinor;\n'
              '  const ZfaMoney(this.amountMinor);\n'
              '}\n'
              '\n'
              'final class ZfaMoneyMockData {\n'
              '  ZfaMoneyMockData._();\n'
              '\n'
              '$seedMethods\n'
              '}\n',
        );
        writeWallet();

        expect(await foreign(), contains('ZfaMoney'));
      },
    );

    test(
      'a foreign generated concrete implementing an archetype base is seeded',
      () async {
        write(
          'money.dart',
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
              '\n'
              '@ZorphyValue()\n'
              r'abstract class $ZfaMoney {'
              '\n'
              '  int get amountMinor;\n'
              '}\n'
              '\n'
              'final class ZfaMoney implements ZorphyValueBase {\n'
              '  @override\n'
              '  final int amountMinor;\n'
              '  const ZfaMoney(this.amountMinor);\n'
              '}\n'
              '\n'
              'final class ZfaMoneyMockData {\n'
              '  ZfaMoneyMockData._();\n'
              '\n'
              '$seedMethods\n'
              '}\n',
        );
        writeWallet();

        expect(await foreign(), contains('ZfaMoney'));
      },
    );

    test(
      'a local class shadowing the foreign concrete is not seeded',
      () async {
        write(
          'money.dart',
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
              '\n'
              '@ZorphyValue()\n'
              r'abstract class $ZfaMoney {'
              '\n'
              '  int get amountMinor;\n'
              '}\n'
              '\n'
              r'final class ZfaMoney implements $ZfaMoney {'
              '\n'
              '  @override\n'
              '  final int amountMinor;\n'
              '  const ZfaMoney(this.amountMinor);\n'
              '}\n'
              '\n'
              'final class ZfaMoneyMockData {\n'
              '  ZfaMoneyMockData._();\n'
              '\n'
              '$seedMethods\n'
              '}\n',
        );
        writeWallet(extra: 'class ZfaMoney {\n  const ZfaMoney();\n}\n\n');

        expect(await foreign(), isEmpty);
      },
    );

    test(
      'a foreign concrete without the contract or an archetype base is refused',
      () async {
        write(
          'money.dart',
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
              '\n'
              '@ZorphyValue()\n'
              r'abstract class $ZfaMoney {'
              '\n'
              '  int get amountMinor;\n'
              '}\n'
              '\n'
              'final class ZfaMoney {\n'
              '  final int amountMinor;\n'
              '  const ZfaMoney(this.amountMinor);\n'
              '}\n'
              '\n'
              'final class ZfaMoneyMockData {\n'
              '  ZfaMoneyMockData._();\n'
              '\n'
              '$seedMethods\n'
              '}\n',
        );
        writeWallet();

        expect(await foreign(), isEmpty);
      },
    );
  });

  test(
    'foreignMockContracts preserves an import prefix on the field type',
    () async {
      // #1439: a foreign archetype referenced through an import prefix
      // (`p.ZfaMoney`) must register under the prefixed spelling so the emitter
      // seeds `p.ZfaMoneyMockData`, not the bare (unresolved) name.
      write(
        'foreign.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $ZfaMoney {'
            '\n'
            '  int get amountMinor;\n'
            '}\n\n'
            r'final class ZfaMoney implements $ZfaMoney {'
            '\n'
            '  const ZfaMoney(this.amountMinor);'
            '\n'
            '  @override\n'
            '  final int amountMinor;\n'
            '}\n\n'
            'final class ZfaMoneyMockData {\n'
            '  ZfaMoneyMockData._();\n\n'
            '  static ZfaMoney single({int seed = 0, int depth = 0}) =>\n'
            '      ZfaMoney(seed + 1000);\n\n'
            '  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'consumer.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'foreign.dart' as p;\n"
            "part 'consumer.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $Holder {'
            '\n'
            '  p.ZfaMoney get money;\n'
            '}\n',
      );
      final libraries = await resolveAll(['foreign.dart', 'consumer.dart']);
      final root = libraries.firstWhere(
        (l) => l.uri.pathSegments.last == 'consumer.dart',
      );
      final ir = await irOfLibraries(root, libraries);
      expect(foreignMockContracts(root, ir), contains('p.ZfaMoney'));
    },
  );
}
