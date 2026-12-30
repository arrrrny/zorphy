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
            expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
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
          expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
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
        final absRoot = Uri.file('${root.path}/my_pkg').toString();
        writeConfig(root.path, {'my_pkg': absRoot});
        final nested = Directory('${root.path}/n')..createSync(recursive: true);
        inCwd(nested.path, () {
          expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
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
          expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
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
          expect(findPackageConfigRoot('my_pkg'), '${root.path}/my_pkg');
        });
      } finally {
        root.deleteSync(recursive: true);
      }
    });
  });
}
