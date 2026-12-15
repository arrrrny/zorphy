// TDD for issue #386 (ZRP-013): the typed v3 `ZorphyPlugin` pipeline.
//
// A third-party plugin must be able to inspect a node's v3 archetype through a
// typed [PluginContext] (archetype, principalKey, fields, isUnionRoot /
// isUnionVariant) and transform the emitted `code_builder` specs through typed
// hooks (`transformClass`, `transformUnionRoot`, `transformPatch`,
// `transformDescriptor`, `extraLibraryDirectives`).
//
// The acceptance contract this file pins:
//   1. a plugin can read every [PluginContext] facet off a real resolved node;
//   2. each typed hook is invoked for the surface it owns and its transformed
//      spec reaches the emitted output;
//   3. an EMPTY [PluginRegistry] is the identity — every spec it returns emits
//      byte-identical to the spec handed in (no regressions);
//   4. the pipeline emits through `code_builder` only (no `StringBuffer`).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/plugin/plugin_context.dart';
import 'package:zorphy/src/plugin/plugin_context_from_node.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

ZorphyFieldIr _field(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool sealedRoot = false,
  bool concreteLeaf = true,
  bool isUnion = false,
  String? principalKey,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> subTypes = const [],
}) {
  final clean = concreteTypeName(className);
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: clean,
    archetype: archetype,
    isSealedRoot: sealedRoot,
    isAbstractIntermediate: !sealedRoot && !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    isUnion: isUnion,
    principalKeyFields: principalKey == null
        ? const []
        : List<String>.unmodifiable([principalKey]),
    superTypes: const [],
    directSubTypes: subTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'kind',
    discriminatorValue: clean.toLowerCase(),
    fields: fields,
  );
}

/// A sealed `@ZorphyUnion` root (`$Status`) with two value variants.
ZorphyNodeIr _unionRoot() {
  final loading = _node(
    r'$Loading',
    archetype: ArchetypeKind.value,
    isUnion: true,
    fields: [_field('progress', 'double')],
  );
  final done = _node(r'$Done', archetype: ArchetypeKind.value, isUnion: true);
  return _node(
    r'$Status',
    archetype: ArchetypeKind.value,
    sealedRoot: true,
    concreteLeaf: false,
    isUnion: true,
    subTypes: [loading, done],
  );
}

/// A representative emitted class spec, the shape every archetype emitter
/// hands the pipeline (`PolymorphicClassEmitter`, `EntityDescriptorGenerator`,
/// `PolymorphicPatchEmitter` all build [Class] specs).
Class _classSpec(String name) => Class((c) {
  c.name = name;
  c.fields.add(
    Field((f) {
      f.name = 'value';
      f.type = refer('String');
    }),
  );
});

/// A plugin that records which hook fired and tags the class it transforms with
/// a marker method, so the test can prove the transform reached the output.
final class _RecordingPlugin extends ZorphyPlugin {
  _RecordingPlugin();

  final List<String> calls = <String>[];

  /// Method names present on the spec each [transformClass] call RECEIVED, in
  /// call order — so a test can prove a plugin saw its predecessor's output
  /// (the fold), not the original spec handed to every plugin unchanged.
  final List<List<String>> receivedClassMethods = <List<String>>[];

  @override
  Class transformClass(Class spec, PluginContext context) {
    calls.add('class:${context.cleanName}');
    receivedClassMethods.add(
      spec.methods.map((method) => method.name ?? '').toList(growable: false),
    );
    return _tagged(spec, 'pluginClass');
  }

  @override
  Class transformUnionRoot(Class spec, PluginContext context) {
    calls.add('unionRoot:${context.cleanName}');
    return _tagged(spec, 'pluginUnionRoot');
  }

  @override
  Class transformPatch(Class spec, PluginContext context) {
    calls.add('patch:${context.cleanName}');
    return _tagged(spec, 'pluginPatch');
  }

  @override
  Class transformDescriptor(Class spec, PluginContext context) {
    calls.add('descriptor:${context.cleanName}');
    return _tagged(spec, 'pluginDescriptor');
  }

  @override
  List<Directive> extraLibraryDirectives(PluginContext context) {
    calls.add('directives:${context.cleanName}');
    return <Directive>[];
  }

  Class _tagged(Class spec, String marker) => Class((c) {
    c.name = spec.name;
    for (final field in spec.fields) {
      c.fields.add(field);
    }
    c.methods.add(
      Method((m) {
        m.name = marker;
        m.returns = refer('String');
        m.body = const Code("''");
      }),
    );
  });
}

void main() {
  final emitter = ZorphyEmitter();

  group('PluginContext', () {
    test('exposes every v3 archetype facet off a resolved node', () {
      final unionRoot = _unionRoot();
      final context = pluginContextFromNode(unionRoot);

      expect(context.archetype, ZorphyArchetype.union);
      expect(context.isUnionRoot, isTrue);
      expect(context.isUnionVariant, isFalse);
      expect(context.cleanName, 'Status');

      final variant = pluginContextFromNode(unionRoot.directSubTypes.first);
      expect(variant.archetype, ZorphyArchetype.union);
      expect(variant.isUnionRoot, isFalse);
      expect(variant.isUnionVariant, isTrue);
      expect(variant.fields.map((f) => f.name), contains('progress'));
    });

    test('an entity node carries its principal key and entity archetype', () {
      final product = _node(
        r'$Product',
        archetype: ArchetypeKind.entity,
        principalKey: 'id',
        fields: [_field('id', 'String'), _field('price', 'double')],
      );
      final context = pluginContextFromNode(product);

      expect(context.archetype, ZorphyArchetype.entity);
      expect(context.principalKey, 'id');
      expect(context.isUnionRoot, isFalse);
      expect(context.isUnionVariant, isFalse);
      expect(context.fields.map((f) => f.name), ['id', 'price']);
    });

    test('a plain value is distinct from a union', () {
      final greeting = _node(
        r'$Greeting',
        archetype: ArchetypeKind.value,
        fields: [_field('message', 'String')],
      );
      expect(pluginContextFromNode(greeting).archetype, ZorphyArchetype.value);
    });
  });

  group('PluginRegistry — identity when empty', () {
    test('every hook returns a byte-identical spec for an empty registry', () {
      const registry = PluginRegistry();
      final context = pluginContextFromNode(_unionRoot());
      final spec = _classSpec('Status');

      expect(registry.isEmpty, isTrue);
      expect(
        emitter.emitSpecs([registry.transformClass(spec, context)]),
        emitter.emitSpecs([spec]),
      );
      expect(
        emitter.emitSpecs([registry.transformUnionRoot(spec, context)]),
        emitter.emitSpecs([spec]),
      );
      expect(
        emitter.emitSpecs([registry.transformPatch(spec, context)]),
        emitter.emitSpecs([spec]),
      );
      expect(
        emitter.emitSpecs([registry.transformDescriptor(spec, context)]),
        emitter.emitSpecs([spec]),
      );
      expect(registry.extraLibraryDirectives(context), isEmpty);
    });
  });

  group('PluginRegistry — typed transforms reach the output', () {
    test('transformClass tags every class it is given', () {
      final plugin = _RecordingPlugin();
      final registry = PluginRegistry([plugin]);
      final context = pluginContextFromNode(_unionRoot());

      final output = emitter.emitSpecs([
        registry.transformClass(_classSpec('Status'), context),
      ]);

      expect(plugin.calls, contains('class:Status'));
      expect(output, contains('pluginClass'));
    });

    test('transformUnionRoot tags a union root after transformClass', () {
      final plugin = _RecordingPlugin();
      final registry = PluginRegistry([plugin]);
      final context = pluginContextFromNode(_unionRoot());

      var spec = registry.transformClass(_classSpec('Status'), context);
      spec = registry.transformUnionRoot(spec, context);
      final output = emitter.emitSpecs([spec]);

      expect(plugin.calls, contains('unionRoot:Status'));
      expect(output, contains('pluginUnionRoot'));
      // Both hooks ran, in order: class first, then the union-root pass.
      expect(
        plugin.calls.indexOf('class:Status'),
        lessThan(plugin.calls.indexOf('unionRoot:Status')),
      );
    });

    test('transformPatch and transformDescriptor reach their own surfaces', () {
      final plugin = _RecordingPlugin();
      final registry = PluginRegistry([plugin]);
      final context = pluginContextFromNode(_unionRoot());

      final patchOut = emitter.emitSpecs([
        registry.transformPatch(_classSpec('StatusPatch'), context),
      ]);
      final descriptorOut = emitter.emitSpecs([
        registry.transformDescriptor(_classSpec('_StatusDescriptor'), context),
      ]);

      expect(plugin.calls, contains('patch:Status'));
      expect(plugin.calls, contains('descriptor:Status'));
      expect(patchOut, contains('pluginPatch'));
      expect(descriptorOut, contains('pluginDescriptor'));
    });

    test('plugins fold in order — plugin N sees plugin N-1 output', () {
      final first = _RecordingPlugin();
      final second = _RecordingPlugin();
      final registry = PluginRegistry([first, second]);
      final context = pluginContextFromNode(_unionRoot());

      registry.transformClass(_classSpec('Status'), context);

      // Both plugins recorded the call; the registry applied them in order.
      expect(first.calls, contains('class:Status'));
      expect(second.calls, contains('class:Status'));

      // The fold is real: the first plugin received the bare spec (no methods),
      // and the second received the first's output — carrying its `pluginClass`
      // marker method. A registry that handed the original spec to every plugin
      // would leave the second's received methods empty and fail here.
      expect(first.receivedClassMethods.single, isNot(contains('pluginClass')));
      expect(second.receivedClassMethods.single, contains('pluginClass'));
    });

    test('extraLibraryDirectives concatenates across plugins', () {
      final a = _DirectivePlugin('a');
      final b = _DirectivePlugin('b');
      final registry = PluginRegistry([a, b]);
      final context = pluginContextFromNode(_unionRoot());

      final directives = registry.extraLibraryDirectives(context);
      expect(directives, hasLength(2));
    });
  });
}

/// A plugin contributing one named directive, to prove directives accumulate.
final class _DirectivePlugin extends ZorphyPlugin {
  _DirectivePlugin(this.name);

  final String name;

  @override
  List<Directive> extraLibraryDirectives(PluginContext context) => <Directive>[
    Directive.import('package:example/$name.dart'),
  ];
}
