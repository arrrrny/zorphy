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
    },
  );
}
