import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

void main() {
  final context = const PluginContext(
    archetype: ZorphyArchetype.entity,
    cleanName: 'Product',
    principalKey: 'id',
    principalKeyFields: ['id'],
    fields: [],
    isUnionRoot: false,
    isUnionVariant: false,
  );

  test(
    'plugin hook defaults are identity and contribute no required imports',
    () {
      const plugin = _IdentityPlugin();
      final spec = Class((builder) => builder.name = 'Product');

      expect(plugin.transformClass(spec, context), same(spec));
      expect(plugin.transformUnionRoot(spec, context), same(spec));
      expect(plugin.transformPatch(spec, context), same(spec));
      expect(plugin.transformDescriptor(spec, context), same(spec));
      expect(plugin.requiredImports(context), isEmpty);
    },
  );

  test('empty registry is the identity at every seam', () {
    const registry = PluginRegistry();
    final spec = Class((builder) => builder.name = 'Product');

    expect(registry.plugins, isEmpty);
    expect(registry.isEmpty, isTrue);
    expect(registry.transformClass(spec, context), same(spec));
    expect(registry.transformUnionRoot(spec, context), same(spec));
    expect(registry.transformPatch(spec, context), same(spec));
    expect(registry.transformDescriptor(spec, context), same(spec));
    expect(registry.requiredImports(context), isEmpty);
  });

  test('registry folds every transform hook in plugin order', () {
    final first = _RecordingPlugin('first');
    final second = _RecordingPlugin('second');
    final registry = PluginRegistry([first, second]);
    final spec = Class((builder) => builder.name = 'Product');

    expect(registry.isEmpty, isFalse);
    expect(registry.plugins, [first, second]);
    expect(registry.transformClass(spec, context).name, 'Product-first-second');
    expect(
      registry.transformUnionRoot(spec, context).name,
      'Product-first-second',
    );
    expect(registry.transformPatch(spec, context).name, 'Product-first-second');
    expect(
      registry.transformDescriptor(spec, context).name,
      'Product-first-second',
    );
    expect(first.contexts, everyElement(same(context)));
    expect(second.contexts, everyElement(same(context)));
  });

  test('registry concatenates required imports in plugin order', () {
    final first = _DirectivePlugin('first');
    final second = _DirectivePlugin('second');
    final registry = PluginRegistry([first, second]);

    final directives = registry.requiredImports(context);

    expect(directives, hasLength(2));
    expect(directives[0], isA<Directive>());
    expect(directives[1], isA<Directive>());
    expect(first.contexts, [context]);
    expect(second.contexts, [context]);
  });
}

final class _IdentityPlugin extends ZorphyPlugin {
  const _IdentityPlugin();
}

final class _RecordingPlugin extends ZorphyPlugin {
  final String label;
  final List<PluginContext> contexts = [];

  _RecordingPlugin(this.label);

  Class _append(Class spec, PluginContext context) {
    contexts.add(context);
    return Class((builder) {
      builder.name = '${spec.name}-$label';
      builder.fields.addAll(spec.fields);
      builder.methods.addAll(spec.methods);
    });
  }

  @override
  Class transformClass(Class spec, PluginContext context) =>
      _append(spec, context);

  @override
  Class transformUnionRoot(Class spec, PluginContext context) =>
      _append(spec, context);

  @override
  Class transformPatch(Class spec, PluginContext context) =>
      _append(spec, context);

  @override
  Class transformDescriptor(Class spec, PluginContext context) =>
      _append(spec, context);
}

final class _DirectivePlugin extends ZorphyPlugin {
  final String label;
  final List<PluginContext> contexts = [];

  _DirectivePlugin(this.label);

  @override
  List<Directive> requiredImports(PluginContext context) {
    contexts.add(context);
    return [Directive.import('package:$label/$label.dart')];
  }
}
