// Mirrored asserting test for `lib/src/shared_part_builder_emission.dart`
// (AGENTS.md §3.9): the emission/validation helpers moved here in the #1344
// decomposition. Each test drives them through the builder library that
// `part of`s them, with the real analyzer (see the harness), so the public
// surface of the split is pinned exactly as before the split.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import 'support/shared_part_builder_harness.dart';

/// A resolver that maps each fixture library to its own asset id, so a
/// multi-library IR graph keeps every library in the cache key and the parsed
/// set. Mirrors the harness `SingleLibraryResolver` but per-library — the stock
/// one collapses every element to `lib/nodes.dart`, which would drop a second
/// library from the parsed set.
class _MultiLibraryResolver implements Resolver {
  _MultiLibraryResolver(this.dir, this._libraries);

  final Directory dir;
  final List<LibraryElement> _libraries;

  static AssetId _assetIdFor(LibraryElement library, Directory dir) {
    final file = Uri.parse(library.uri.toString()).toFilePath();
    return AssetId('test_pkg', 'lib/${file.substring(dir.path.length + 1)}');
  }

  @override
  Future<bool> isLibrary(AssetId assetId) async => true;

  @override
  Stream<LibraryElement> get libraries => Stream.value(_libraries.first);

  @override
  Future<AstNode?> astNodeFor(
    Fragment fragment, {
    bool resolve = false,
  }) async => null;

  @override
  Future<CompilationUnit> compilationUnitFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) => throw UnimplementedError();

  @override
  Future<LibraryElement> libraryFor(
    AssetId assetId, {
    bool allowSyntaxErrors = false,
  }) async => _libraries.firstWhere((l) => _assetIdFor(l, dir) == assetId);

  @override
  Future<LibraryElement?> findLibraryByName(String libraryName) async => null;

  @override
  Future<AssetId> assetIdForElement(Element element) async =>
      _assetIdFor(element is LibraryElement ? element : element.library!, dir);
}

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

  /// Resolves [source] as `nodes.dart` together with [extraFiles], passing all
  /// of them to the IR resolver so imported nodes are in the graph before the
  /// visibility filter — the old single-root helper never contained them.
  Future<(LibraryElement, PolymorphicIr)> irOfMulti(
    String source,
    List<String> extraFiles,
  ) async {
    final path = '${tempDir.path}/nodes.dart';
    File(path).writeAsStringSync(source);
    final root = await resolveSharedPartRoot(tempDir.path, 'nodes.dart');
    final extras = <LibraryElement>[];
    final digests = <String, String>{'lib/nodes.dart': 'd1'};
    for (final f in extraFiles) {
      extras.add(await resolveSharedPartRoot(tempDir.path, f));
      digests['lib/$f'] = 'd1';
    }
    final libraries = [root, ...extras];
    final buildStep = CapturingBuildStep(
      _MultiLibraryResolver(tempDir, libraries),
      digests,
    );
    final ir = await resolveSharedPartIrWithCacheForTest(
      buildStep,
      libraries,
      root,
    );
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

@ZorphyEntity(principalKey: #id)
abstract class \$Visible {
  String get id;
}
''');
    final (library, ir) = await irOfMulti(
      '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'hidden.dart' hide Hidden;
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Holder {
  String get id;
}
''',
      ['hidden.dart'],
    );
    // The imported node is in the graph before the visibility filter, so the
    // exclusion below is exercised rather than passing on an empty graph.
    expect(ir.nodes.values.map((n) => n.cleanName), contains('Hidden'));
    expect(visibleNodeNames(library, ir), isNot(contains('Hidden')));
    // The unhidden control from the same library is retained.
    expect(visibleNodeNames(library, ir), contains('Visible'));
  });

  test('visibleNodeNames: a later show clause narrows the namespace', () async {
    write('shown.dart', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Alpha {
  String get id;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Beta {
  String get id;
}
''');
    final (library, ir) = await irOfMulti(
      '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'shown.dart' show Alpha, Beta show Beta;
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Holder {
  String get id;
}
''',
      ['shown.dart'],
    );
    expect(
      ir.nodes.values.map((n) => n.cleanName),
      containsAll(['Alpha', 'Beta']),
    );
    // Each show combinator filters the namespace the previous one produced, so
    // Beta (listed last) is visible while Alpha (dropped by the second clause)
    // is not — the old OR kept Alpha.
    expect(visibleNodeNames(library, ir), isNot(contains('Alpha')));
    expect(visibleNodeNames(library, ir), contains('Beta'));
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
