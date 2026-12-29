// TDD for issue #1461 (option A): the ArchetypeComposer carries a
// [PluginRegistry] and applies the typed hooks to the emitted classes — a
// union root through transformClass then transformUnionRoot, patches through
// transformPatch, descriptors through transformDescriptor, everything else
// through transformClass — while an EMPTY registry stays the identity
// (byte-identical output), preserving the #386 acceptance.
//
// RED first: the composer has no registry and no transform seam.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

import 'composer_fixtures.dart';

/// Tags every class it receives with the hook that fired and the class name,
/// so the test proves which hook the composer routed each surface to.
final class _TaggingPlugin extends ZorphyPlugin {
  @override
  Class transformClass(Class spec, PluginContext context) =>
      _tag(spec, 'transformClass');

  @override
  Class transformUnionRoot(Class spec, PluginContext context) =>
      _tag(spec, 'transformUnionRoot');

  @override
  Class transformPatch(Class spec, PluginContext context) =>
      _tag(spec, 'transformPatch');

  @override
  Class transformDescriptor(Class spec, PluginContext context) =>
      _tag(spec, 'transformDescriptor');

  Class _tag(Class spec, String hook) =>
      spec.rebuild((b) => b.docs.add('/// $hook:${spec.name}'));
}

void main() {
  group('ArchetypeComposer + PluginRegistry wiring', () {
    test('routes each surface to its typed hook', () async {
      final registry = PluginRegistry([_TaggingPlugin()]);

      final out = await composeFixture(fixtureSource, registry: registry);

      // The entity class goes through transformClass...
      expect(out, contains('/// transformClass:Product'));
      // ...its patch through transformPatch...
      expect(out, contains('/// transformPatch:ProductPatch'));
      // ...and its descriptor through transformDescriptor.
      expect(out, contains('/// transformDescriptor:_ProductDescriptor'));
      // The union root goes through transformClass AND transformUnionRoot,
      // in that order (the union-root pass runs after the class pass).
      expect(out, contains('/// transformClass:Status'));
      expect(out, contains('/// transformUnionRoot:Status'));
    });

    test(
      'an EMPTY registry is the identity: byte-identical to no registry',
      () async {
        final withEmpty = await composeFixture(
          fixtureSource,
          registry: const PluginRegistry(),
        );
        final plain = await composeFixture(fixtureSource);

        expect(
          withEmpty,
          equals(plain),
          reason:
              'an empty registry must not change the composed fragment '
              '(#386 acceptance)',
        );
      },
    );
  });
}
