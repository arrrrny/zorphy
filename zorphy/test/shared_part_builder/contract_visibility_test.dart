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
import 'package:build/build.dart';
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
      final root = await resolve('nodes.dart');
      final ir = await irOf(root, 'nodes.dart');
      final visible = visibleNodeNames(root, ir);
      // The local Holder is addressable; the hidden Sibling is not.
      expect(visible, contains('Holder'));
      expect(visible, isNot(contains('Sibling')));
    },
  );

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
}
