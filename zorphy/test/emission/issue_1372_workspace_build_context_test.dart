import 'dart:convert';
import 'dart:io';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';

import 'package:zorphy/src/shared_part_builder.dart';

/// Regression for arrrrny/zorphy#1372 (workspace build-context gap).
///
/// build_runner maps EVERY package root to an `asset:` URI in the
/// [BuildStep]'s [PackageConfig] (build_step_impl `_transformToAssetUris`), so
/// the in-memory root carries no filesystem path. The consumer's
/// `analysis_options.yaml` (`formatter: trailing_commas: preserve`, as in
/// zuraffa_ast) only exists on disk, in a `.dart_tool/package_config.json`
/// whose root is a `file:` URI. The emitter must recover that file root by
/// walking up from the build working directory (the consumer package dir) to
/// the nearest `.dart_tool/package_config.json` and resolve the consumer
/// library through it — otherwise it defaults to `automate`, the emit is the
/// attached-multiline form, and the consumer's own `dart format` gate rewrites
/// it to the expanded form (red).
///
/// These drive the REAL resolution path (`consumerTrailingCommas`, which the
/// builder calls with `inputLibrary.uri` and `buildStep.inputId`) with the
/// exact build-context shape: asset: in-memory root, file: root on disk,
/// cwd = the consumer package dir one level under the workspace root that
/// holds the .dart_tool/package_config.json.
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('issue1372_ws_');
    // The consumer package, mirroring zuraffa_ast: analysis_options with
    // trailing_commas: preserve and a lib/ entry point.
    File('${tempDir.path}/analysis_options.yaml').writeAsStringSync(
      'formatter:\n'
      '  trailing_commas: preserve\n',
    );
    Directory('${tempDir.path}/lib').createSync(recursive: true);
    File('${tempDir.path}/lib/nodes.dart').writeAsStringSync('part of unused;');
    // The ON-DISK package config, mirroring the workspace root
    // .dart_tool/package_config.json: a FILE root for the package.
    Directory('${tempDir.path}/.dart_tool').createSync(recursive: true);
    File('${tempDir.path}/.dart_tool/package_config.json').writeAsStringSync(
      jsonEncode({
        'version': 1,
        'packages': [
          {
            'name': 'test_pkg',
            'rootUri': '../',
            'packageUri': 'lib/',
            'languageVersion': '3.11',
          },
        ],
      }),
    );
    // The build cwd is the CONSUMER PACKAGE dir (zuraffa_ast), one level
    // under the workspace root holding the .dart_tool/package_config.json.
    Directory('${tempDir.path}/packages/test_pkg').createSync(recursive: true);
  });

  /// Runs [body] with the build working directory overridden to the consumer
  /// package dir through a zone-local [IOOverrides] — the walk-up resolves the
  /// on-disk package root from there — without changing the process-wide cwd,
  /// so concurrent suites keep their repository-relative paths
  /// (review of #1424).
  T withBuildCwd<T>(T Function() body) => IOOverrides.runZoned(
    body,
    getCurrentDirectory: () => Directory('${tempDir.path}/packages/test_pkg'),
  );

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('workspace build context: asset: in-memory root + on-disk file root '
      '(#1372)', () {
    test(
      'resolves preserve through the cwd walk-up to the on-disk file root',
      () {
        // The build-step PackageConfig maps the root to asset: (no filesystem
        // path) — the shape build_step_impl `_transformToAssetUris` produces.
        final assetPkgConfig = PackageConfig([
          Package(
            'test_pkg',
            Uri.parse('asset:test_pkg/'),
            languageVersion: LanguageVersion(3, 11),
          ),
        ]);
        final resolved = withBuildCwd(
          () => consumerTrailingCommas(
            assetPkgConfig,
            AssetId('test_pkg', 'lib/nodes.dart'),
            Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
          ),
        );
        expect(
          resolved,
          TrailingCommas.preserve,
          reason:
              'the asset: in-memory root has no filesystem path, but the '
              'on-disk .dart_tool/package_config.json (reachable via the cwd '
              'walk-up from the package dir) carries the file root; the '
              'emitter must recover it and honor trailing_commas: preserve '
              '(#1372 workspace build-context gap)',
        );
      },
    );

    test('a package absent from the on-disk config still defaults to '
        'automate (never guess)', () {
      final assetPkgConfig = PackageConfig([
        Package(
          'unknown_pkg',
          Uri.parse('asset:unknown_pkg/'),
          languageVersion: LanguageVersion(3, 11),
        ),
      ]);
      final resolved = withBuildCwd(
        () => consumerTrailingCommas(
          assetPkgConfig,
          AssetId('unknown_pkg', 'lib/nodes.dart'),
          Uri.parse('asset:packages/unknown_pkg/lib/nodes.dart'),
        ),
      );
      expect(
        resolved,
        TrailingCommas.automate,
        reason:
            'no on-disk config lists the package, so there is no options '
            'file to read; the builder must not guess preserve',
      );
    });
  });
}
