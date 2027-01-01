// Mirrored asserting test for `lib/src/shared_part_builder.dart`
// (AGENTS.md §3.9): the same-package closure that feeds the archetype
// resolver, and the node names the composer may address from one library.
//
// Each fixture library is resolved by the real analyzer; the generated parts
// are deliberately NOT written unless a test says so, because in a real build
// a sibling's part is an output of the same build phase and unreadable while
// this library resolves.

@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:logging/logging.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import 'support/shared_part_builder_harness.dart';

/// One large sealed family (14 leaves) declaring grouped parts — the
/// entrypoint forwarding test builds this at a low threshold.
String _groupedLargeSource() {
  final b = StringBuffer()
    ..write("import 'package:zorphy_annotation/zorphy_annotation.dart';\n");
  for (var i = 1; i <= 60; i++) {
    b.writeln("part 'nodes.zorphy.part$i.dart';");
  }
  b.write(r'''
@ZorphyValue()
sealed class $BigNode {
  String get id;
}
''');
  for (var i = 0; i < 14; i++) {
    final leaf = '\$BigLeaf${i.toString().padLeft(3, '0')}';
    b.writeln(
      '@ZorphyValue()\n'
      'final class $leaf implements \$BigNode {\n'
      '  $leaf({required this.id});\n'
      '  @override\n'
      '  final String id;\n'
      '}\n',
    );
  }
  return b.toString();
}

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

  /// Composes `nodes.dart` and returns the written part.
  Future<String> buildNodes() async {
    final root = await resolve('nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    await zorphyBuilder(BuilderOptions.empty).build(buildStep);
    return buildStep.written.values.single;
  }

  /// The IR of `nodes.dart` alone, through the builder's own cached resolver.
  Future<PolymorphicIr> irOfNodes() async {
    final root = await resolve('nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    return resolveSharedPartIrWithCacheForTest(buildStep, [root], root);
  }

  void writeSibling() {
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
  }

  /// `nodes.dart` with a plain local `Sibling` (no codec) and a holder field
  /// of that type. The barrel decides what the archetype side contributes.
  void writeShadowingHolder() {
    write(
      'nodes.dart',
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "import 'barrel.dart';\n"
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
  }

  /// A field naming a codec-bearing sibling through the barrel.
  void writeWireHolder() {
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
  }

  /// The local class declares no codec, so the field must stay a scalar: a
  /// nested-node classification would call a `toWire`/`fromWire` that does
  /// not exist on it.
  void expectScalarSibling(String output) {
    expect(
      output,
      contains("map['sibling'] = this.sibling;"),
      reason: 'the local Sibling declares no wire codec',
    );
    expect(
      output,
      isNot(contains('Sibling.fromWire(')),
      reason: 'the local Sibling declares no fromWire',
    );
  }

  group('generator diagnostics reach the build log', () {
    // A union whose unnamed redirecting factory the parser drops with a
    // warning: the fixture that drives the forwarding below.
    void writeUnnamedRedirectUnion() {
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyUnion()\n'
            r'abstract class $Price {'
            '\n'
            r'  factory $Price(int min, int max) = $PriceRange;'
            '\n'
            '}\n\n'
            r'class $PriceRange implements $Price {'
            '\n'
            '  final int min;\n'
            '  final int max;\n'
            r'  const $PriceRange(this.min, this.max);'
            '\n'
            '}\n',
      );
    }

    Future<CapturingBuildStep> buildStepForNodes() async {
      final root = await resolve('nodes.dart');
      return CapturingBuildStep(SingleLibraryResolver(root), {
        'lib/nodes.dart': 'd1',
      });
    }

    // The emitter and the parser publish through `package:logging`; with
    // hierarchical logging off a non-root logger publishes to `Logger.root`,
    // which build_runner never listens on. The builder must forward those
    // records to its own `log` zone logger, or `zorphy build` loses them.
    test('a parser warning is forwarded to the build log', () async {
      writeUnnamedRedirectUnion();
      final buildStep = await buildStepForNodes();
      // Detached: its records stay on its own stream instead of re-entering
      // the root controller mid-dispatch the way a plain logger would.
      final buildLogger = Logger.detached('build.bridge.test');
      final forwarded = <LogRecord>[];
      final subscription = buildLogger.onRecord.listen(forwarded.add);
      addTearDown(subscription.cancel);

      await runZoned(
        () => zorphyBuilder(BuilderOptions.empty).build(buildStep),
        zoneValues: {#buildLog: buildLogger},
      );

      expect(forwarded, isNotEmpty);
      final record = forwarded.first;
      expect(record.level, Level.WARNING);
      expect(record.message, contains('skipped unnamed redirecting factory'));
    });

    test('a warning forwarded through a plain logger does not re-enter the '
        'root stream mid-dispatch', () async {
      writeUnnamedRedirectUnion();
      final buildStep = await buildStepForNodes();
      // A PLAIN logger publishes to `Logger.root` synchronously, exactly as
      // build_runner's line-by-line display does from its `message` path.
      // Forwarding inline would add to the root controller while it is
      // still dispatching and raise `Cannot fire new event`.
      final buildLogger = Logger('build.bridge.reentrant');
      final forwarded = <LogRecord>[];
      final subscription = Logger.root.onRecord
          .where((record) => record.loggerName == buildLogger.fullName)
          .listen(forwarded.add);
      addTearDown(subscription.cancel);

      await runZoned(
        () => zorphyBuilder(BuilderOptions.empty).build(buildStep),
        zoneValues: {#buildLog: buildLogger},
      );

      expect(forwarded, isNotEmpty);
      expect(
        forwarded.first.message,
        contains('skipped unnamed redirecting factory'),
      );
    });
  });

  group('the same-package closure and the names it addresses', () {
    test('a barrel export carries the sibling archetype', () async {
      writeSibling();
      write('barrel.dart', "export 'sibling.dart';\n");
      writeWireHolder();

      expect(
        await buildNodes(),
        contains(
          "map['sibling'] = this.sibling.toWire("
          'depth: depth + 1, maxDepth: maxDepth);',
        ),
      );
    });

    test('a hidden export does not make its archetype addressable', () async {
      writeSibling();
      write('barrel.dart', "export 'sibling.dart' hide Sibling;\n");
      writeShadowingHolder();

      expectScalarSibling(await buildNodes());
    });

    test(
      'a local class keeps its identity over a same-named archetype',
      () async {
        writeSibling();
        write('barrel.dart', "export 'sibling.dart';\n");
        writeShadowingHolder();

        expectScalarSibling(await buildNodes());
      },
    );

    test('a readable sibling class keeps the archetype addressable', () async {
      writeSibling();
      write(
        'sibling.zorphy.dart',
        "part of 'sibling.dart';\n\n"
            r'class Sibling extends $Sibling {'
            '\n'
            '  Sibling(this.id);\n\n'
            '  @override\n'
            '  final String id;\n'
            '}\n',
      );
      write('barrel.dart', "export 'sibling.dart';\n");
      writeWireHolder();

      expect(await buildNodes(), contains('Sibling.fromWire('));
    });

    // arrrrny/zorphy#1257: the union root lives in the imported library's
    // generated part, which is a same-phase output and therefore unreadable
    // while this library resolves. The spec in the source library still names
    // the wire interface the generated root carries.
    test('an imported union root keeps its interface codec', () async {
      write(
        'union.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'union.zorphy.dart';\n\n"
            '@ZorphyUnion()\n'
            r'abstract class $Price implements PriceGraphqlWire {'
            '\n'
            r'  factory $Price.range(int min, int max) = $PriceRange;'
            '\n'
            '}\n\n'
            r'class $PriceRange implements $Price, PriceGraphqlWire {'
            '\n'
            '  final int min;\n'
            '  final int max;\n'
            '  const \$PriceRange(this.min, this.max);\n\n'
            '  @override\n'
            '  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>'
            " {'min': min, 'max': max};\n"
            '}\n\n'
            'abstract interface class PriceGraphqlWire {\n'
            '  static ZorphyBoundaryResult<PriceGraphqlWire> fromWire(\n'
            '    Map<String, Object?> raw, {\n'
            '    ZorphyWireMode mode = ZorphyWireMode.tolerant,\n'
            '    int depth = 0,\n'
            '    int maxDepth = 64,\n'
            '  }) => throw UnimplementedError();\n\n'
            '  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'union.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyEntity(principalKey: #id)\n'
            r'abstract class $Doc {'
            '\n'
            '  String get id;\n'
            '  Price get price;\n'
            '}\n',
      );

      final output = await buildNodes();
      expect(output, contains('PriceGraphqlWire.fromWire('));
      expect(output, isNot(contains('Price.fromWire(')));
    });

    // arrrrny/zorphy#1277: the imported value's generated part is a
    // same-phase output too, so the wire class is absent while the intent
    // library resolves. The spec's fields decide acceptance, and the emitted
    // intent still addresses the class by its clean name.
    test('an imported value with an unreadable part keeps its codec', () async {
      write(
        'contract.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'contract.zorphy.dart';\n"
            '\n'
            '@ZorphyValue()\n'
            r'abstract class $Imported {'
            '\n'
            '  String get note;\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'contract.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyIntent(replaySafe: false)\n'
            r'abstract class $ProbeIntent {'
            '\n'
            r'  $Imported get data;'
            '\n'
            '}\n',
      );

      final output = await buildNodes();
      expect(output, contains('Imported.fromWire('));
      expect(output, contains('this.data.toWire('));
    });
  });

  group('visibleNodeNames', () {
    test('a node declared by the library itself is addressable', () async {
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'nodes.zorphy.dart';\n\n"
            '@ZorphyValue()\n'
            r'abstract class $LoadPhase {'
            '\n'
            '  String get name;\n'
            '}\n',
      );

      expect(
        visibleNodeNames(await resolve('nodes.dart'), await irOfNodes()),
        contains('LoadPhase'),
      );
    });

    test('a hand-built node carries no library identity to hide', () async {
      write('nodes.dart', 'class Plain {}\n');
      final node = ZorphyNodeIr(
        className: r'$LoadPhase',
        cleanName: 'LoadPhase',
        archetype: ArchetypeKind.value,
        isSealedRoot: false,
        isAbstractIntermediate: false,
        isConcreteLeaf: true,
        superTypes: const [],
        directSubTypes: const [],
        allConcreteLeaves: const [],
        discriminatorKey: 'discriminator',
        discriminatorValue: 'loadPhase',
        fields: const [],
      );
      final ir = PolymorphicIr(
        nodes: {node.qualifiedName: node},
        roots: [node],
        diagnostics: const [],
      );

      expect(
        visibleNodeNames(await resolve('nodes.dart'), ir),
        contains('LoadPhase'),
      );
    });
  });

  group('foreignMockContracts', () {
    const seedMethods = '''
  static ZfaMoney single({int seed = 0, int depth = 0}) =>
      ZfaMoney(seed + 1000);

  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) =>
      single(seed: seed, depth: depth);''';

    /// `money.dart`: an archetype from a library the wallet imports but the
    /// run does not resolve (the zuraffa_core shape of arrrrny/zorphy#1262).
    void writeMoney({String methods = seedMethods}) {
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
            '$methods\n'
            '}\n',
      );
    }

    /// `nodes.dart`: a wallet whose field is typed with the foreign class.
    void writeWallet({
      String importLine = "import 'money.dart';",
      String extra = '',
    }) {
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '$importLine\n'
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

    Future<Set<String>> foreign() async =>
        foreignMockContracts(await resolve('nodes.dart'), await irOfNodes());

    test('a foreign archetype both halves can name is registered', () async {
      writeMoney();
      writeWallet();

      expect(await foreign(), contains('ZfaMoney'));
    });

    test('a hidden contract falls back to the MockData library', () async {
      writeMoney();
      writeWallet(
        importLine: "import 'money.dart' show ZfaMoney, ZfaMoneyMockData;",
      );

      expect(await foreign(), contains('ZfaMoney'));
    });

    test('a local class shadowing the MockData is not the archetype', () async {
      writeMoney();
      // The imported annotated `$ZfaMoney` is still in scope, but the seed
      // would call the consumer's class, which has no seed builders.
      writeWallet(extra: 'class ZfaMoneyMockData {}\n\n');

      expect(await foreign(), isEmpty);
    });

    test('a local class shadowing the archetype is not seeded', () async {
      writeMoney();
      // The imported `$ZfaMoney` and `ZfaMoneyMockData` pass a MockData-only
      // check, but the field is typed with the consumer's unrelated class.
      writeWallet(extra: 'class ZfaMoney {\n  const ZfaMoney();\n}\n\n');

      expect(await foreign(), isEmpty);
    });

    test(
      'a shadowing class that implements the contract is not seeded',
      () async {
        writeMoney();
        // The contract test alone accepts this class, but the imported
        // `ZfaMoneyMockData.single()` returns the FOREIGN concrete
        // `ZfaMoney`, which is not assignable to the consumer's
        // implementation of the same contract.
        writeWallet(
          extra:
              r'class ZfaMoney implements $ZfaMoney {'
              '\n'
              '  @override\n'
              '  int get amountMinor => 0;\n'
              '}\n\n',
        );

        expect(await foreign(), isEmpty);
      },
    );

    test(
      'a maybeSingle returning a non-assignable type is not registered',
      () async {
        writeMoney(
          methods: '''
  static ZfaMoney single({int seed = 0, int depth = 0}) =>
      ZfaMoney(seed + 1000);

  static Object? maybeSingle({int seed = 0, int depth = 0}) => null;''',
        );
        writeWallet();

        expect(await foreign(), isEmpty);
      },
    );

    test('a MockData without single is not registered', () async {
      writeMoney(
        methods: '''
  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) => null;''',
      );
      writeWallet();

      expect(await foreign(), isEmpty);
    });

    test('a MockData without maybeSingle is not registered', () async {
      writeMoney(
        methods: '''
  static ZfaMoney single({int seed = 0, int depth = 0}) => ZfaMoney(seed);''',
      );
      writeWallet();

      expect(await foreign(), isEmpty);
    });

    test('a zorphy-generated concrete (ZorphyValueBase, not the archetype contract) is seeded', () async {
      // The real emitter's shape: the concrete implements the archetype
      // base, never its `$` contract (#1301). The old supertype-only check
      // rejected this; the fix accepts it via the base interface.
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $ZfaMoney {'
            '\n'
            '  int get amountMinor;\n'
            '}\n'
            '\n'
            r'final class ZfaMoney implements ZorphyValueBase {'
            '\n'
            '  @override\n'
            '  final int amountMinor;\n'
            '  const ZfaMoney(this.amountMinor);\n'
            '}\n'
            '\n'
            'final class ZfaMoneyMockData {\n'
            '  ZfaMoneyMockData._();\n'
            '\n'
            '  static ZfaMoney single({int seed = 0, int depth = 0}) =>\n'
            '      ZfaMoney(seed + 1000);\n'
            '\n'
            '  static ZfaMoney? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      writeWallet();

      expect(await foreign(), contains('ZfaMoney'));
    });

    test('a zorphy-generated entity concrete (ZorphyEntityBase, not the archetype contract) is seeded', () async {
      // The real emitter's entity shape: the concrete implements
      // ZorphyEntityBase<Id>, never its `$` contract (#1301). Without the
      // entity base in _archetypeBaseNames this fixture would be refused.
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            r'@ZorphyEntity(principalKey: #id)'
            '\n'
            r'abstract class $ZfaEntity {'
            '\n'
            '  String get id;\n'
            '}\n'
            '\n'
            r'final class ZfaEntity implements ZorphyEntityBase<String> {'
            '\n'
            '  @override\n'
            '  final String id;\n'
            '  const ZfaEntity(this.id);\n'
            '}\n'
            '\n'
            'final class ZfaEntityMockData {\n'
            '  ZfaEntityMockData._();\n'
            '\n'
            '  static ZfaEntity single({int seed = 0, int depth = 0}) =>\n'
            '      ZfaEntity(seed.toString());\n'
            '\n'
            '  static ZfaEntity? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Wallet {'
            '\n'
            '  ZfaEntity get balance;\n'
            '}\n',
      );

      expect(await foreign(), contains('ZfaEntity'));
    });

    test('a zorphy-generated union concrete (ZorphyUnionBase, not the archetype contract) is seeded', () async {
      // The real emitter's union shape: the concrete implements
      // ZorphyUnionBase, never its `$` contract (#1301). Without the union
      // base in _archetypeBaseNames this fixture would be refused.
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            r'@ZorphyUnion()'
            '\n'
            r'abstract class $ZfaUnion {'
            '\n'
            '  int get id;\n'
            '}\n'
            '\n'
            r'final class ZfaUnion implements ZorphyUnionBase {'
            '\n'
            '  @override\n'
            '  final int id;\n'
            '  const ZfaUnion(this.id);\n'
            '}\n'
            '\n'
            'final class ZfaUnionMockData {\n'
            '  ZfaUnionMockData._();\n'
            '\n'
            '  static ZfaUnion single({int seed = 0, int depth = 0}) =>\n'
            '      ZfaUnion(seed + 1000);\n'
            '\n'
            '  static ZfaUnion? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Wallet {'
            '\n'
            '  ZfaUnion get balance;\n'
            '}\n',
      );

      expect(await foreign(), contains('ZfaUnion'));
    });

    test('a non-archetype with a MockData is not registered', () async {
      // No `$Plain` contract exists, so there is no archetype to seed through
      // even though PlainMockData exposes the seed builders (#1301 criterion 2).
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            '/// Not an archetype: no \$Plain contract, so its MockData is refused.\n'
            'final class Plain {}\n'
            '\n'
            'final class PlainMockData {\n'
            '  PlainMockData._();\n'
            '\n'
            '  static Plain single({int seed = 0, int depth = 0}) => Plain();\n'
            '\n'
            '  static Plain? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Wallet {'
            '\n'
            '  Plain? get plain;\n'
            '}\n',
      );

      expect(await foreign(), isEmpty);
    });

    test('a local look-alike base is not a zorphy archetype (#1301 hardening)', () async {
      // A foreign library declares its OWN `ZorphyValueBase` and implements
      // it with a non-archetype `Plain`, alongside a parseable annotated
      // `$Plain` contract and assignable `PlainMockData` builders. A name-only
      // base lookup would accept `Plain` and register it; the
      // declaring-library check must refuse it. (money.dart is resolved, not
      // built, in this unit test, so the annotated `$Plain` and the
      // hand-written `Plain` coexist without a generated-concrete clash.)
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            '// Foreign look-alike base, shadowing the canonical\n'
            '// zorphy_annotation base a generated concrete implements.\n'
            'abstract class ZorphyValueBase {}\n'
            '\n'
            'final class Plain implements ZorphyValueBase {\n'
            '  const Plain();\n'
            '}\n'
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Plain {'
            '\n'
            '  int get value;\n'
            '}\n'
            '\n'
            'final class PlainMockData {\n'
            '  PlainMockData._();\n'
            '\n'
            '  static Plain single({int seed = 0, int depth = 0}) => Plain();\n'
            '\n'
            '  static Plain? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Wallet {'
            '\n'
            '  Plain? get plain;\n'
            '}\n',
      );

      expect(await foreign(), isEmpty);
    });

    test('a non-archetype with a parseable contract is refused at the archetype '
        'check, not the contract lookup (#1301 isolation)', () async {
      // The contract lookup must PASS here: the contract is parseable and
      // PlainMockData is its sibling in the same library. Plain implements
      // neither the contract nor any archetype base, so the ONLY thing that
      // can refuse it is the archetype check — isolating criterion 2 from
      // the contract lookup. money.dart is resolved, not built, so the
      // annotated $Plain emits no clashing concrete.
      write(
        'money.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Plain {'
            '\n'
            '  int get value;\n'
            '}\n'
            '\n'
            '/// Not a zorphy archetype: implements no contract and no base\n'
            '/// interface, so the archetype check refuses it.\n'
            'final class Plain {}\n'
            '\n'
            'final class PlainMockData {\n'
            '  PlainMockData._();\n'
            '\n'
            '  static Plain single({int seed = 0, int depth = 0}) => Plain();\n'
            '\n'
            '  static Plain? maybeSingle({int seed = 0, int depth = 0}) =>\n'
            '      single(seed: seed, depth: depth);\n'
            '}\n',
      );
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'money.dart';\n"
            "part 'nodes.zorphy.dart';\n"
            '\n'
            r'@ZorphyValue()'
            '\n'
            r'abstract class $Wallet {'
            '\n'
            '  Plain? get plain;\n'
            '}\n',
      );

      expect(await foreign(), isEmpty);
    });

    test('an archetype of this run is not registered as foreign', () async {
      // Declared by the wallet library itself: it is already in the IR's
      // known contracts, so registering it as foreign would be redundant.
      write(
        'nodes.dart',
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "part 'nodes.zorphy.dart';\n"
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
            '}\n'
            '\n'
            '@ZorphyValue()\n'
            r'abstract class $Wallet {'
            '\n'
            '  ZfaMoney get balance;\n'
            '}\n',
      );

      expect(await foreign(), isEmpty);
    });
  });

  group('languageVersionOf', () {
    final packageConfig = PackageConfig([
      Package(
        'test_pkg',
        Uri.directory(Directory.current.path),
        languageVersion: LanguageVersion(3, 11),
      ),
    ]);

    // A build asset's uri is `package:<pkg>/<path>` (or `asset:` outside
    // lib/); `packageOf` resolves only filesystem uris and answers null for
    // it, which used to leave the formatter on the latest style (issue #1232).
    test('resolves a package: uri by name', () {
      expect(
        languageVersionOf(packageConfig, AssetId('test_pkg', 'lib/nodes.dart')),
        LanguageVersion(3, 11),
      );
    });

    test('resolves an asset: uri by name', () {
      expect(
        languageVersionOf(packageConfig, AssetId('test_pkg', 'src/nodes.dart')),
        LanguageVersion(3, 11),
      );
    });

    test('an unknown package resolves to null', () {
      expect(
        languageVersionOf(
          packageConfig,
          AssetId('other_pkg', 'lib/nodes.dart'),
        ),
        isNull,
      );
    });
  });

  group('groupedPartThresholdFromOptions (#1730)', () {
    test('absent falls back to the default threshold', () {
      expect(
        groupedPartThresholdFromOptions(BuilderOptions.empty),
        kDefaultGroupedPartThreshold,
      );
    });
    test('parses an integer string and trims whitespace', () {
      expect(
        groupedPartThresholdFromOptions(
          BuilderOptions({'grouped_part_threshold': ' 42 '}),
        ),
        42,
      );
    });
    test('a non-integer string throws (fail closed, naming the key)', () {
      expect(
        () => groupedPartThresholdFromOptions(
          BuilderOptions({'grouped_part_threshold': 'abc'}),
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
    test('0 and negatives disable grouping', () {
      expect(
        groupedPartThresholdFromOptions(
          BuilderOptions({'grouped_part_threshold': 0}),
        ),
        0,
      );
      expect(
        groupedPartThresholdFromOptions(
          BuilderOptions({'grouped_part_threshold': -5}),
        ),
        -5,
      );
    });
  });

  group('zorphySharedPartBuilder forwards the threshold (#1730)', () {
    test(
      'a low threshold emits grouped parts through the entrypoint',
      () async {
        Directory('${tempDir.path}/lib').createSync(recursive: true);
        write('lib/nodes.dart', _groupedLargeSource());
        for (var i = 1; i <= 60; i++) {
          File('${tempDir.path}/lib/nodes.zorphy.part$i.dart')
              .writeAsStringSync('');
        }
        final root = await resolveSharedPartRootResolver(
          tempDir.path,
          'lib/nodes.dart',
        );
        final buildStep = CapturingBuildStep(
          root,
          {'lib/nodes.dart': 'd1'},
          inputId: AssetId('test_pkg', 'lib/nodes.dart'),
          packageConfig: PackageConfig([
            Package('test_pkg', Uri.directory(tempDir.path)),
          ]),
        );
        await zorphySharedPartBuilder(
          BuilderOptions({'grouped_part_threshold': 400}),
        ).build(buildStep);
        expect(
          buildStep.written.keys.where((k) => k.contains('.part')),
          isNotEmpty,
          reason:
              'the entrypoint did not forward the threshold to grouped output',
        );
        expect(
          buildStep.written.containsKey('lib/nodes.zorphy.dart'),
          isFalse,
          reason:
              'a grouped build must not also write the single colocated part',
        );
      },
    );
  });
}
