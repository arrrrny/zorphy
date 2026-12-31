// Pair test for zorphy/lib/src/shared_part_builder_emission.dart (AGENTS.md
// §3.9). The file's own logic is the #1358 language-version choice in
// `canonicalFormatVersion`, which `_format` uses to pick the formatter's
// language version. The end-to-end behaviour — a 3.11 consumer receiving the
// repo-canonical split output instead of the collapsed 3.11 pub form — is
// pinned by `test/emission/issue_1358_emitter_format_test.dart` and the
// updated #1232 case in `test/emission/shared_part_builder_format_test.dart`.
//
// Restores the successive-show coverage the rewrite dropped: a later `show`
// clause narrows the namespace the previous one produced (coderabbit nitpick
// on #1363), from the base suite.

@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:pub_semver/pub_semver.dart';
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

  group('canonicalFormatVersion (#1366: format at the consumer langver)', () {
    test('a 3.12 consumer formats at 3.12', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 12)),
        Version.parse('3.12.0'),
      );
    });

    test('a 3.11 consumer formats at 3.11', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 11)),
        Version.parse('3.11.0'),
      );
    });

    test('leaves a 3.13 consumer at 3.13', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 13)),
        Version.parse('3.13.0'),
      );
    });

    test('leaves a 3.14 consumer at 3.14', () {
      expect(
        canonicalFormatVersion(LanguageVersion(3, 14)),
        Version.parse('3.14.0'),
      );
    });

    test('leaves a 4.0 consumer at 4.0 (no downward bump)', () {
      expect(
        canonicalFormatVersion(LanguageVersion(4, 0)),
        Version.parse('4.0.0'),
      );
    });

    test('falls back to latest when the language version is unknown', () {
      expect(canonicalFormatVersion(null), DartFormatter.latestLanguageVersion);
    });
  });

  group('visibleNodeNames: successive show (#1358)', () {
    test('a later show clause narrows the namespace', () async {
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
  });

  group('package:-URI library path does not double lib/ (review of #1376)', () {
    /// Fixture: the real library at `lib/nodes.dart` carries a `preserve`
    /// policy, and a decoy `lib/lib/analysis_options.yaml` (automate) sits at
    /// the DOUBLED path the old resolver constructed for a standard
    /// `package:pkg/lib/x.dart` URI — so the standard form fails on the old
    /// code and passes on the fix, while the lib-relative form passes on both.
    PackageConfig preserveWithDoubledDecoy() {
      Directory('${tempDir.path}/lib').createSync(recursive: true);
      Directory('${tempDir.path}/lib/lib').createSync();
      File('${tempDir.path}/lib/nodes.dart')
          .writeAsStringSync('part of unused;');
      File('${tempDir.path}/lib/analysis_options.yaml')
          .writeAsStringSync('formatter:\n  trailing_commas: preserve\n');
      File('${tempDir.path}/lib/lib/analysis_options.yaml')
          .writeAsStringSync('formatter:\n  trailing_commas: automate\n');
      return PackageConfig([Package('test_pkg', Uri.directory(tempDir.path))]);
    }

    test(
      'a standard package:pkg/lib/x.dart URI resolves to <root>/lib/x.dart',
      () {
        final resolved = consumerTrailingCommas(
          preserveWithDoubledDecoy(),
          AssetId('test_pkg', 'lib/nodes.dart'),
          Uri.parse('package:test_pkg/lib/nodes.dart'),
        );
        expect(
          resolved,
          TrailingCommas.preserve,
          reason:
              'the standard package: URI must resolve through <root>/lib, '
              'not the doubled <root>/lib/lib path (review of #1376)',
        );
      },
    );

    test('a lib-relative package:pkg/x.dart URI still resolves to <root>/lib/x.dart', () {
      final resolved = consumerTrailingCommas(
        preserveWithDoubledDecoy(),
        AssetId('test_pkg', 'lib/nodes.dart'),
        Uri.parse('package:test_pkg/nodes.dart'),
      );
      expect(
        resolved,
        TrailingCommas.preserve,
        reason:
            'a lib-relative package: URI must still map to <root>/lib/x.dart',
      );
    });
  });

  group('build-context asset: input resolution (#1379)', () {
    /// Fixture: a consumer whose analysis_options.yaml asks for
    /// `trailing_commas: preserve`, with the library at `lib/nodes.dart`.
    PackageConfig preserveFixture() {
      File('${tempDir.path}/analysis_options.yaml')
          .writeAsStringSync('formatter:\n  trailing_commas: preserve\n');
      Directory('${tempDir.path}/lib').createSync(recursive: true);
      File('${tempDir.path}/lib/nodes.dart')
          .writeAsStringSync('part of unused;');
      return PackageConfig([Package('test_pkg', Uri.directory(tempDir.path))]);
    }

    test(
      'an asset: inputLibraryUri with a package-set AssetId resolves preserve '
      '(the realistic build_runner asset shape)',
      () {
        final resolved = consumerTrailingCommas(
          preserveFixture(),
          AssetId('test_pkg', 'lib/nodes.dart'),
          Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
        );
        expect(
          resolved,
          TrailingCommas.preserve,
          reason:
              'an asset: input URI must resolve the consumer options '
              'through the AssetId package root (#1379)',
        );
      },
    );

    test('an asset: inputLibraryUri with an empty-package AssetId derives the '
        'package from the asset:packages/<pkg>/ path and resolves preserve '
        '(the #1379 bug: used to default to automate)', () {
      final resolved = consumerTrailingCommas(
        preserveFixture(),
        AssetId('', 'lib/nodes.dart'),
        Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
      );
      expect(
        resolved,
        TrailingCommas.preserve,
        reason:
            'an asset: AssetId with no package must derive the package '
            'from the asset path (#1379)',
      );
    });

    test('a package with no resolvable filesystem root defaults to automate '
        '(never guesses preserve)', () {
      final resolved = consumerTrailingCommas(
        PackageConfig(const <Package>[]),
        AssetId('test_pkg', 'lib/nodes.dart'),
        Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
      );
      expect(
        resolved,
        TrailingCommas.automate,
        reason:
            'no resolvable root means no options file; default to '
            'automate rather than guess (#1379)',
      );
    });
  });

  group('fs-root candidate order prefers lib/ (review of #1424)', () {
    /// Fixture: the walk-up recovers a file root for `test_pkg` from an
    /// on-disk `.dart_tool/package_config.json`, and BOTH `<root>/nodes.dart`
    /// (automate decoy) and `<root>/lib/nodes.dart` (preserve) exist. A
    /// `package:` URI whose rest does not start with `lib/` must prefer the
    /// lib-relative candidate.
    PackageConfig assetRootWithDecoys() {
      Directory('${tempDir.path}/.dart_tool').createSync(recursive: true);
      File('${tempDir.path}/.dart_tool/package_config.json').writeAsStringSync(
        '{"version":1,"packages":[{"name":"test_pkg",'
        '"rootUri":"../","packageUri":"lib/","languageVersion":"3.11"}]}',
      );
      // Root-level decoy: automate options + a root-level nodes.dart.
      File('${tempDir.path}/analysis_options.yaml')
          .writeAsStringSync('formatter:\n  trailing_commas: automate\n');
      File('${tempDir.path}/nodes.dart').writeAsStringSync('part of unused;');
      // The lib/ file: preserve options.
      Directory('${tempDir.path}/lib').createSync(recursive: true);
      File('${tempDir.path}/lib/analysis_options.yaml')
          .writeAsStringSync('formatter:\n  trailing_commas: preserve\n');
      File('${tempDir.path}/lib/nodes.dart')
          .writeAsStringSync('part of unused;');
      // An in-memory asset: root so the walk-up candidates are what resolve.
      return PackageConfig([
        Package(
          'test_pkg',
          Uri.parse('asset:test_pkg/'),
          languageVersion: LanguageVersion(3, 11),
        ),
      ]);
    }

    test('a package: URI with a non-lib/ rest prefers <root>/lib/<rest> '
        'when both exist (review of #1424)', () {
      final resolved = IOOverrides.runZoned(
        () => consumerTrailingCommas(
          assetRootWithDecoys(),
          AssetId('test_pkg', 'lib/nodes.dart'),
          Uri.parse('package:test_pkg/nodes.dart'),
        ),
        getCurrentDirectory: () => Directory(tempDir.path),
      );
      expect(
        resolved,
        TrailingCommas.preserve,
        reason:
            'when both <root>/nodes.dart (automate) and '
            '<root>/lib/nodes.dart (preserve) exist, a package: URI with a '
            'non-lib/ rest must prefer the lib-relative candidate '
            '(review of #1424)',
      );
    });
  });

  group('_format formatter memoization (#1592)', () {
    test('reuses one DartFormatter for identical (languageVersion, trailingCommas) and rebuilds on change', () {
      resetFormatterCachesForTest();
      const source = 'class a { int get x => 1; }';
      // Same key twice: the formatter must be reused (one construction).
      formatSourceForTest(source, languageVersion: LanguageVersion(3, 12));
      expect(
        formatterConstructionsForTest,
        1,
        reason: 'expected one memoized DartFormatter for the first call',
      );
      formatSourceForTest(source, languageVersion: LanguageVersion(3, 12));
      expect(
        formatterConstructionsForTest,
        1,
        reason:
            'the DartFormatter was not reused across build steps with '
            'identical (languageVersion, trailingCommas) (#1592)',
      );
      // A different language version rebuilds.
      formatSourceForTest(source, languageVersion: LanguageVersion(3, 11));
      expect(
        formatterConstructionsForTest,
        2,
        reason: 'a different language version must rebuild the formatter',
      );
      // A different trailing-commas policy rebuilds.
      formatSourceForTest(
        source,
        languageVersion: LanguageVersion(3, 11),
        trailingCommas: TrailingCommas.preserve,
      );
      expect(
        formatterConstructionsForTest,
        3,
        reason: 'a different trailingCommas policy must rebuild the formatter',
      );
    });
  });

  group('_format formatter failure (#1490)', () {
    test('unparseable emitted Dart throws InvalidGenerationSourceError naming the file and cause', () {
      // Before the fix _format returned the raw source; after, it throws with
      // the file and the dart_style cause.
      expect(
        () => formatSourceForTest(
          'class { broken (',
          sourcePath: 'lib/nodes.zorphy.dart',
        ),
        throwsA(
          predicate((e) {
            final msg = (e as dynamic).message.toString();
            return msg.contains('dart_style') &&
                msg.contains('lib/nodes.zorphy.dart');
          }, 'formatter failure names the file and the dart_style cause'),
        ),
      );
    });
  });
}
