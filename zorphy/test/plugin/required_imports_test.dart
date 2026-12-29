// TDD for issue #1461 (option A): the plugin surface's `extraLibraryDirectives`
// is REPLACED by required-import validation/diagnostics. A plugin declares the
// imports its generated code needs via `requiredImports`; the pipeline folds
// them across the registry and VALIDATES them against the owning library's
// imports — a part file cannot carry imports, so a missing import produces a
// diagnostic comment in the generated part instead of a compile error or a
// silently ignored directive.
//
// RED first: `requiredImports` does not exist and the composer does not
// validate imports.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

import 'composer_fixtures.dart';

/// A plugin that requires `dart:meta` and a package the fixture does not
/// import — both must be diagnosed when not provided.
final class _ImportsPlugin extends ZorphyPlugin {
  const _ImportsPlugin();

  @override
  List<Directive> requiredImports(PluginContext context) => [
    Directive.import('dart:meta'),
    Directive.import('package:missing/missing.dart'),
  ];
}

/// A plugin that requires only the annotation import the fixture already has.
final class _SatisfiedImportsPlugin extends ZorphyPlugin {
  const _SatisfiedImportsPlugin();

  @override
  List<Directive> requiredImports(PluginContext context) => [
    Directive.import('package:zorphy_annotation/zorphy_annotation.dart'),
  ];
}

void main() {
  group('PluginRegistry.requiredImports folding', () {
    test('folds required imports across plugins in order', () {
      final first = _ImportsPlugin();
      final second = _SatisfiedImportsPlugin();
      final registry = PluginRegistry([first, second]);
      final context = _context();

      final imports = registry.requiredImports(context);

      expect(imports, hasLength(3));
      expect(imports.map((d) => d.url), contains('dart:meta'));
      expect(
        imports.map((d) => d.url),
        contains('package:missing/missing.dart'),
      );
      expect(
        imports.map((d) => d.url),
        contains('package:zorphy_annotation/zorphy_annotation.dart'),
      );
    });
  });

  group('composer required-import validation/diagnostics', () {
    test('a missing import becomes a diagnostic comment in the part', () async {
      // The fixture imports only the annotation package; the plugin's
      // `dart:meta` and `package:missing/missing.dart` are NOT provided, so
      // both must be diagnosed.
      final out = await composeFixture(
        fixtureSource,
        registry: PluginRegistry([_ImportsPlugin()]),
        providedImportUris: {
          'package:zorphy_annotation/zorphy_annotation.dart',
        },
      );

      expect(out, contains('dart:meta'));
      expect(out, contains('package:missing/missing.dart'));
      expect(out, contains('diagnostic'));
    });

    test('a provided import produces no diagnostic', () async {
      final out = await composeFixture(
        fixtureSource,
        registry: PluginRegistry([_SatisfiedImportsPlugin()]),
        providedImportUris: {
          'package:zorphy_annotation/zorphy_annotation.dart',
        },
      );

      expect(
        out,
        isNot(contains('diagnostic')),
        reason:
            'an import the owning library already provides needs no '
            'diagnostic',
      );
    });

    test(
      'an EMPTY registry produces no diagnostics and no transform',
      () async {
        final out = await composeFixture(
          fixtureSource,
          registry: const PluginRegistry(),
          providedImportUris: {
            'package:zorphy_annotation/zorphy_annotation.dart',
          },
        );
        final plain = await composeFixture(fixtureSource);

        expect(out, equals(plain));
        expect(out, isNot(contains('diagnostic')));
      },
    );
  });
}

// A minimal context for the pure folding test (no analyzer needed).
PluginContext _context() => PluginContext(
  archetype: ZorphyArchetype.entity,
  cleanName: 'Product',
  principalKey: 'id',
  principalKeyFields: const <String>['id'],
  fields: const <PluginField>[],
  isUnionRoot: false,
  isUnionVariant: false,
);
