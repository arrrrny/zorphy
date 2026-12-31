// Paired test for
// zorphy/lib/src/shared_part_builder/builder_core_support.dart — the
// same-package graph enumeration, generated-part filter and session cache key
// helpers behind the shared-part builder (AGENTS.md §3.9).

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    SharedPartCacheDebug.reset();
    tempDir = makeSharedPartFixtureDir('test/.shared_part_builder_support_tmp');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'validFor keys on the analysis session when present, else the root',
    () async {
      final libDir = Directory('${tempDir.path}/lib')..createSync();
      File('${libDir.path}/nodes.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
      final libs = await resolveLibrariesFromSession(libDir.path, [
        'nodes.dart',
      ]);
      final root = libs.single;
      final session = root.session;
      expect(SharedPartCacheDebug.validFor(session, root, session), isTrue);
      expect(SharedPartCacheDebug.validFor(Object(), root, session), isFalse);
      expect(SharedPartCacheDebug.validFor(null, root, root), isTrue);
      expect(SharedPartCacheDebug.validFor(null, root, Object()), isFalse);
    },
  );

  test('the package graph enumerates lib/ but skips generated parts', () async {
    final libDir = Directory('${tempDir.path}/lib')..createSync();
    File('${libDir.path}/nodes.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Shape {
  String get id;
}
''');
    File('${libDir.path}/nodes.g.dart').writeAsStringSync('// generated\n');
    File('${libDir.path}/nodes.zorphy.dart')
        .writeAsStringSync('// generated\n');
    final libs = await resolveLibrariesFromSession(libDir.path, ['nodes.dart']);
    final root = libs.single;
    final resolver = MultiLibraryResolver({
      AssetId('test_pkg', 'lib/nodes.dart'): root,
      AssetId('test_pkg', 'lib/nodes.g.dart'): root,
      AssetId('test_pkg', 'lib/nodes.zorphy.dart'): root,
    });
    final buildStep = CapturingBuildStep(
      resolver,
      {'lib/nodes.dart': 'd1'},
      inputId: AssetId('test_pkg', 'lib/nodes.dart'),
      packageConfig: PackageConfig([
        Package('test_pkg', Uri.directory(tempDir.path)),
      ]),
    );
    await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
    final graph = SharedPartCacheDebug.packageGraphLibrariesFor(
      root.session,
      tempDir.path,
    );
    expect(
      graph,
      hasLength(1),
      reason: '.g.dart and .zorphy.dart files must be skipped from the graph',
    );
    expect(graph.single, endsWith('lib/nodes.dart'));
  });

  // #1582: the single authoritative package_config.json walk-up helper.
  // These exercise the real filesystem (temp dirs with real
  // .dart_tool/package_config.json files), never a stub.
  group('findPackageConfigRoot — single authoritative walk-up (#1582)', () {
    /// Writes `<root>/.dart_tool/package_config.json` listing [packages]
    /// (name -> rootUri) and returns the config path. Real filesystem.
    String writeConfig(String root, Map<String, String> packages) {
      final entries = packages.entries
          .map(
            (e) =>
                '    {"name": "${e.key}", "rootUri": "${e.value}", '
                '"packageUri": "lib/", "languageVersion": "2.12"}',
          )
          .join(',\n');
      final dotTool = Directory('$root/.dart_tool')
        ..createSync(recursive: true);
      final config = '${dotTool.path}/package_config.json';
      File(config).writeAsStringSync('{\n  "packages": [\n$entries\n  ]\n}\n');
      return config;
    }

    /// Runs [body] with the process cwd set to [dir], restoring it after.
    void inCwd(String dir, void Function() body) {
      final prev = Directory.current;
      Directory.current = dir;
      try {
        body();
      } finally {
        Directory.current = prev;
      }
    }

    test(
      'walks up from a nested dir to the nearest config listing the package',
      () {
        final root = Directory.systemTemp.createTempSync('zorphy_fc1_');
        try {
          Directory('${root.path}/my_pkg/lib').createSync(recursive: true);
          File('${root.path}/my_pkg/lib/a.dart').writeAsStringSync('');
          writeConfig(root.path, {'my_pkg': '../my_pkg'});
          final nested = Directory('${root.path}/a/b/c')
            ..createSync(recursive: true);
          inCwd(nested.path, () {
            expect(
              findPackageConfigRoot('my_pkg'),
              Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
            );
          });
        } finally {
          root.deleteSync(recursive: true);
        }
      },
    );

    test('a nearer config that does not list the package is skipped; the '
        'farther one wins', () {
      final root = Directory.systemTemp.createTempSync('zorphy_fc2_');
      try {
        Directory('${root.path}/my_pkg/lib').createSync(recursive: true);
        File('${root.path}/my_pkg/lib/a.dart').writeAsStringSync('');
        writeConfig(root.path, {'my_pkg': '../my_pkg'});
        final near = Directory('${root.path}/sub/a/.dart_tool')
          ..createSync(recursive: true);
        File('${near.path}/package_config.json').writeAsStringSync(
          '{"packages":[{"name":"other","rootUri":"../other",'
          '"packageUri":"lib/","languageVersion":"2.12"}]}',
        );
        final nested = Directory('${root.path}/sub/a')
          ..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(
            findPackageConfigRoot('my_pkg'),
            Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
          );
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('returns null when no config in the chain lists the package', () {
      final root = Directory.systemTemp.createTempSync('zorphy_fc3_');
      try {
        writeConfig(root.path, {'other_pkg': '../other_pkg'});
        final nested = Directory('${root.path}/x/y')
          ..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(findPackageConfigRoot('my_pkg'), isNull);
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('resolves an absolute file:// rootUri', () {
      final root = Directory.systemTemp.createTempSync('zorphy_fc4_');
      try {
        Directory('${root.path}/my_pkg/lib').createSync(recursive: true);
        File('${root.path}/my_pkg/lib/a.dart').writeAsStringSync('');
        final absRoot = Uri.file(
          Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
        ).toString();
        writeConfig(root.path, {'my_pkg': absRoot});
        final nested = Directory('${root.path}/n')..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(
            findPackageConfigRoot('my_pkg'),
            Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
          );
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('a malformed config is skipped and the walk continues', () {
      final root = Directory.systemTemp.createTempSync('zorphy_fc5_');
      try {
        Directory('${root.path}/my_pkg/lib').createSync(recursive: true);
        File('${root.path}/my_pkg/lib/a.dart').writeAsStringSync('');
        writeConfig(root.path, {'my_pkg': '../my_pkg'});
        final near = Directory('${root.path}/sub/.dart_tool')
          ..createSync(recursive: true);
        File('${near.path}/package_config.json')
            .writeAsStringSync('{ this is not json ');
        final nested = Directory('${root.path}/sub')
          ..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(
            findPackageConfigRoot('my_pkg'),
            Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
          );
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });

    test('a package entry whose root lacks lib/ is not returned; the walk '
        'continues to a farther valid config', () {
      final root = Directory.systemTemp.createTempSync('zorphy_fc6_');
      try {
        final near = Directory('${root.path}/sub/.dart_tool')
          ..createSync(recursive: true);
        File('${near.path}/package_config.json').writeAsStringSync(
          '{"packages":[{"name":"my_pkg","rootUri":"../empty",'
          '"packageUri":"lib/","languageVersion":"2.12"}]}',
        );
        Directory('${root.path}/sub/empty')
            .createSync(recursive: true); // no lib/
        Directory('${root.path}/my_pkg/lib').createSync(recursive: true);
        File('${root.path}/my_pkg/lib/a.dart').writeAsStringSync('');
        writeConfig(root.path, {'my_pkg': '../my_pkg'});
        final nested = Directory('${root.path}/sub')
          ..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(
            findPackageConfigRoot('my_pkg'),
            Directory("${root.path}/my_pkg").resolveSymbolicLinksSync(),
          );
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });
  });

  test(
    'the package graph enumerates lib/ in deterministic path order (#1567)',
    () async {
      final libDir = Directory('${tempDir.path}/lib')..createSync();
      // Created in reverse-sorted order: the unfixed listSync(recursive: true)
      // order is filesystem-defined and not path-sorted, so this is red before
      // the fix and green once the enumeration is sorted by path (#1567).
      final stems = [
        'zeta',
        'alpha',
        'mike',
        'bravo',
        'yankee',
        'charlie',
        'xray',
        'delta',
      ];
      String pascal(String s) => s[0].toUpperCase() + s.substring(1);
      for (final stem in stems) {
        File('${libDir.path}/$stem.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part '$stem.zorphy.dart';

@ZorphyValue()
abstract class \$${pascal(stem)} {
  String get id;
}
''');
        File('${libDir.path}/$stem.zorphy.dart')
            .writeAsStringSync('// generated\n');
      }
      final libs = await resolveLibrariesFromSession(
        libDir.path,
        stems.map((s) => '$s.dart').toList(),
      );
      final resolver = MultiLibraryResolver(
        MultiLibraryResolver.forLibraries(libs),
      );
      final buildStep = CapturingBuildStep(
        resolver,
        {'lib/zeta.dart': 'd1'},
        inputId: AssetId('test_pkg', 'lib/zeta.dart'),
        packageConfig: PackageConfig([
          Package('test_pkg', Uri.directory(tempDir.path)),
        ]),
      );
      await zorphySharedPartBuilder(BuilderOptions.empty).build(buildStep);
      final uris = SharedPartCacheDebug.packageGraphLibrariesFor(
        libs.first.session,
        tempDir.path,
      );
      final relPaths = uris.map((u) {
        const marker = '/lib/';
        final i = u.indexOf(marker);
        return i >= 0 ? u.substring(i + marker.length) : u;
      }).toList();
      expect(
        relPaths,
        [...relPaths]..sort(),
        reason:
            'lib/ enumeration must be path-sorted/deterministic (issue #1567); '
            'got: $relPaths',
      );
    },
  );

  test(
    'Windows-style paths convert to POSIX relative package URIs (#1567)',
    () {
      // #1567: the old p.posix.relative read `\` as a literal character, so a
      // Windows path produced a non-POSIX relative. The fix resolves with the
      // path's own separator style and re-emits POSIX `/`. Exercised with
      // Windows-style strings because a POSIX filesystem never yields `\`.
      expect(
        SharedPartCacheDebug.posixRelative(r'C:\pkg\lib\a.dart', r'C:\pkg\lib'),
        'a.dart',
      );
      expect(
        SharedPartCacheDebug.posixRelative(
          r'C:\pkg\lib\sub\b.dart',
          r'C:\pkg\lib',
        ),
        'sub/b.dart',
      );
      expect(
        SharedPartCacheDebug.posixRelative(
          r'C:\pkg\lib\a\b\c.dart',
          r'C:\pkg\lib',
        ),
        'a/b/c.dart',
      );
      // Negative control: POSIX input (forward slashes, no backslash) is
      // unchanged — the fix must not regress the POSIX path.
      expect(
        SharedPartCacheDebug.posixRelative('/pkg/lib/a.dart', '/pkg/lib'),
        'a.dart',
      );
      // Adversarial: parent traversal outside libDir normalizes to POSIX '..'.
      expect(
        SharedPartCacheDebug.posixRelative(r'C:\other\c.dart', r'C:\pkg\lib'),
        '../../other/c.dart',
      );
      // Mixed separators: entityPath with Windows `\` and libDirPath with POSIX
      // `/` must still resolve correctly. The old `||` detector catches this, but
      // the `||` → `&&` mutant requires BOTH to have backslashes and fails here.
      expect(
        SharedPartCacheDebug.posixRelative(r'C:\pkg\lib\a.dart', 'C:/pkg/lib'),
        'a.dart',
        reason: 'Windows entityPath + POSIX libDirPath must resolve',
      );
      expect(
        SharedPartCacheDebug.posixRelative(
          r'C:\pkg\lib\sub\b.dart',
          'C:/pkg/lib',
        ),
        'sub/b.dart',
        reason: 'Windows entityPath + POSIX libDirPath with subdirectory',
      );
      // Reverse: POSIX entityPath with Windows libDirPath.
      expect(
        SharedPartCacheDebug.posixRelative('C:/pkg/lib/a.dart', r'C:\pkg\lib'),
        'a.dart',
        reason: 'POSIX entityPath + Windows libDirPath must resolve',
      );
      expect(
        SharedPartCacheDebug.posixRelative(
          'C:/pkg/lib/sub/b.dart',
          r'C:\pkg\lib',
        ),
        'sub/b.dart',
        reason: 'POSIX entityPath + Windows libDirPath with subdirectory',
      );
    },
  );
}
