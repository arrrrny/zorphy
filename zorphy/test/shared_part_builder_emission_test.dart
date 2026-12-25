// Mirrored asserting test for `lib/src/shared_part_builder_emission.dart`
// (AGENTS.md §3.9): the emission/validation helpers moved here in the #1344
// decomposition. Each test drives them through the builder library that
// `part of`s them, with the real analyzer (see the harness), so the public
// surface of the split is pinned exactly as before the split.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import 'support/shared_part_builder_harness.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir(
      'test/.shared_part_builder_emission_tmp',
    );
  });
  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void write(String name, String content) =>
      File('${tempDir.path}/$name').writeAsStringSync(content);

  Future<(LibraryElement, PolymorphicIr)> irOf(String source) async {
    final path = '${tempDir.path}/nodes.dart';
    File(path).writeAsStringSync(source);
    final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
    final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
      'lib/nodes.dart': 'd1',
    });
    final ir = await resolveSharedPartIrWithCacheForTest(buildStep, [
      root,
    ], root);
    return (root, ir);
  }

  test(
    'visibleNodeNames: a node declared by the library is addressable',
    () async {
      final (library, ir) = await irOf('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Holder {
  String get id;
}
''');
      expect(visibleNodeNames(library, ir), contains('Holder'));
    },
  );

  test('visibleNodeNames: an import-hidden node is not addressable', () async {
    write('hidden.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Hidden {
  String get id;
}
''');
    final (library, ir) = await irOf('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'hidden.dart' hide \$Hidden;
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Holder {
  String get id;
}
''');
    expect(visibleNodeNames(library, ir), isNot(contains('Hidden')));
  });

  test(
    'visibleMockContracts: a local node with a MockData is a contract',
    () async {
      final (library, ir) = await irOf('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Holder {
  String get id;
}

class HolderMockData {
  static HolderMockData single() => throw UnimplementedError();
  static HolderMockData? maybeSingle() => null;
}
''');
      expect(visibleMockContracts(library, ir), contains('Holder'));
    },
  );

  test('languageVersionOf: an empty package config resolves to null', () {
    expect(
      languageVersionOf(
        PackageConfig(const <Package>[]),
        AssetId('zorphy', 'lib/a.dart'),
      ),
      isNull,
    );
  });
}
