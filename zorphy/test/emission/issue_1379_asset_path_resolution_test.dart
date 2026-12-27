import 'dart:io';

import 'package:build/build.dart';
import 'package:dart_style/dart_style.dart';
import 'package:package_config/package_config.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/shared_part_builder.dart';

import '../support/shared_part_builder_harness.dart';

/// Regression for arrrrny/zorphy#1379: the build_runner context hands the
/// input library as an `asset:` URI with no filesystem path, and the asset
/// id may carry no package. #1372/#1376 resolved the consumer's
/// `analysis_options.yaml` only when the input URI was `file:`/`package:` or
/// the AssetId carried a package whose config root was a `file:` URI — so in
/// the build context the walk resolved to nothing and defaulted to
/// `automate`, and a `trailing_commas: preserve` consumer got the automated
/// form its gate rewrites (the zuaffa_ast build-context block).
///
/// These drive the REAL resolution path (`consumerTrailingCommas`, which the
/// builder calls with `inputLibrary.uri` and `buildStep.inputId`) with
/// `asset:` inputs and a `file:` package-config root, the shape the build
/// context actually produces.
void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = makeSharedPartFixtureDir('test/.shared_part_1379_tmp');
    File('${tempDir.path}/analysis_options.yaml').writeAsStringSync(
      'formatter:\n'
      '  trailing_commas: preserve\n',
    );
    Directory('${tempDir.path}/lib').createSync(recursive: true);
    File('${tempDir.path}/lib/nodes.dart').writeAsStringSync('part of unused;');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  PackageConfig pkgConfig() => PackageConfig([
    Package(
      'test_pkg',
      Uri.directory(tempDir.path),
      languageVersion: LanguageVersion(3, 11),
    ),
  ]);

  group('build-context asset: input resolution (#1379)', () {
    test(
      'asset: inputLibraryUri with a package-set AssetId and a file: root '
      'resolves preserve (guard: the realistic build_runner asset shape)',
      () {
        final resolved = consumerTrailingCommas(
          pkgConfig(),
          AssetId('test_pkg', 'lib/nodes.dart'),
          Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
        );
        expect(
          resolved,
          TrailingCommas.preserve,
          reason:
              'an asset: input URI must still resolve the consumer\'s '
              'analysis_options.yaml through the AssetId package root',
        );
      },
    );

    test(
      'asset: inputLibraryUri with an empty-package AssetId derives the '
      'package from the asset:packages/<pkg>/ path and resolves preserve',
      () {
        final resolved = consumerTrailingCommas(
          pkgConfig(),
          AssetId('', 'lib/nodes.dart'),
          Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
        );
        expect(
          resolved,
          TrailingCommas.preserve,
          reason:
              'an asset: AssetId with no package must still resolve the '
              'consumer options via the package name in the asset path',
        );
      },
    );

    test('package: inputLibraryUri still resolves preserve (guard)', () {
      final resolved = consumerTrailingCommas(
        pkgConfig(),
        AssetId('test_pkg', 'lib/nodes.dart'),
        Uri.parse('package:test_pkg/lib/nodes.dart'),
      );
      expect(
        resolved,
        TrailingCommas.preserve,
        reason:
            'the package: URI form must keep resolving after the '
            'asset: hardening',
      );
    });

    test('a package with no resolvable filesystem root defaults to automate '
        '(documented residual: no path to read the options, never guess)', () {
      // The package is absent from the package config entirely — there is
      // no root to walk from, so the builder must default to automate
      // rather than guess a policy.
      final resolved = consumerTrailingCommas(
        PackageConfig(const <Package>[]),
        AssetId('test_pkg', 'lib/nodes.dart'),
        Uri.parse('asset:packages/test_pkg/lib/nodes.dart'),
      );
      expect(
        resolved,
        TrailingCommas.automate,
        reason:
            'with no resolvable package root there is no options file '
            'to read; the builder must not silently guess preserve',
      );
    });
  });
}
