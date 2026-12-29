// Regressions for arrrrny/zorphy#1439: the builder's package graph must handle
// a TEST/ input (outside lib/ — the old _packageLibraries bailed entirely on
// non-package: URIs) and paths containing SPACES (the old Uri.path / raw
// substring path handling). Both drive the REAL builder through a fixture
// package.
//
// The test/ input extends a lib/ base: the unified graph must include the
// test/ input and the lib/ base and resolve the hierarchy (scheme-aware
// closure keeps the file: base, drops the package: dependency). The spaces
// test exercises Uri.toFilePath() / p.posix.relative for AssetId construction.

@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:build/build.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/fixture_package.dart';
import '../support/shared_part_builder_harness.dart';

const _baseSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'base.zorphy.dart';

@ZorphyValue()
abstract class $Base {
  String get id;
}
''';

const _testInputSource = r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'lib/base.dart';

part 'parent.zorphy.dart';

@ZorphyValue()
abstract class $Parent extends Base {
  int get extra;
}
''';

Future<String> _buildInput(FixturePackage pkg, String inputRelative) async {
  final buildStep = CapturingBuildStep(
    pkg.resolver,
    {'lib/$inputRelative': 'd1'},
    inputId: AssetId(pkg.packageName, inputRelative),
    packageConfig: pkg.packageConfig,
  );
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

void main() {
  test('a test/ input (outside lib/) builds against its lib/ base', () async {
    final pkg = await buildFixturePackage(
      parent: Directory('test/.issue_1439_paths_tmp').absolute.path,
      packageName: 'pathpkg',
      libFiles: {'lib/base.dart': _baseSource},
      testFiles: {'test/parent.dart': _testInputSource},
    );
    addTearDown(() {
      if (pkg.dir.existsSync()) pkg.dir.deleteSync(recursive: true);
    });

    // The input lives in test/ (outside lib/); the old code bailed the full
    // graph on the non-package: URI. The unified graph includes it and the
    // lib/ base, and the scheme-aware closure keeps the file: base.
    final part = await _buildInput(pkg, 'test/parent.dart');
    expect(part, contains('Parent'));
    expect(part, contains('Base'));
  });

  test('a package path containing a space builds correctly', () async {
    final pkg = await buildFixturePackage(
      parent: Directory('test/.issue_1439_paths_tmp/my pkg').absolute.path,
      packageName: 'spacepkg',
      libFiles: {
        'lib/nodes.dart': r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Node {
  String get id;
}
''',
        'lib/other.dart': r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'nodes.dart';

part 'other.zorphy.dart';

@ZorphyValue()
abstract class $Other extends Node {
  int get extra;
}
''',
      },
    );
    addTearDown(() {
      if (pkg.dir.existsSync()) pkg.dir.deleteSync(recursive: true);
    });

    // The directory name contains a space; the builder must resolve the root
    // and AssetIds correctly (toFilePath / p.posix.relative) and emit both
    // libraries (the cross-library link is covered by the cross-lib test).
    final nodesPart = await _buildInput(pkg, 'lib/nodes.dart');
    expect(nodesPart, contains('Node'));
    final otherPart = await _buildInput(pkg, 'lib/other.dart');
    expect(otherPart, contains('Other'));
  });

  test('an asset:-scoped package root is not treated as a filesystem dir',
      () async {
    // #1439: the old code passed a root through Uri.path / a raw substring and
    // would treat an asset: root as a bogus relative filesystem directory.
    // The guard must skip a non-file: root and degrade to the closure (or the
    // walk-up) — never build a bogus path from the asset: URI. A single-library
    // fixture still emits correctly via the closure.
    final pkg = await buildFixturePackage(
      parent: Directory('test/.issue_1439_paths_tmp/assetpkg').absolute.path,
      packageName: 'assetpkg',
      libFiles: {
        'lib/nodes.dart': r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Node {
  String get id;
}
''',
      },
    );
    addTearDown(() {
      if (pkg.dir.existsSync()) pkg.dir.deleteSync(recursive: true);
    });

    // A build-step package config whose root for the package is an asset: URI
    // (not file:) — the builder must not treat it as a directory.
    final assetConfig = PackageConfig([
      Package(
        'assetpkg',
        Uri.parse('asset:assetpkg/'),
        packageUriRoot: Uri.parse('asset:assetpkg/lib/'),
        languageVersion: LanguageVersion.parse('3.0'),
      ),
    ]);
    final buildStep = CapturingBuildStep(
      pkg.resolver,
      {'lib/nodes.dart': 'd1'},
      inputId: AssetId(pkg.packageName, 'lib/nodes.dart'),
      packageConfig: assetConfig,
    );
    await zorphyBuilder(BuilderOptions.empty).build(buildStep);
    final part = buildStep.written.values.single;
    // Either it builds via the closure/walk-up (correct output) or degrades —
    // but it must not crash and must not emit a bogus asset:-derived path.
    expect(part, contains('Node'));
    expect(part, isNot(contains('asset:')));
  });
}
