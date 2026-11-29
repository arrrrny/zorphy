/// The typed v3 plugin surface (issue #386, ZRP-013).
///
/// A [ZorphyPlugin] is a third-party transform over the v3 emission pipeline.
/// It inspects each node through a typed [PluginContext] and returns a
/// transformed `code_builder` spec through one of the typed hooks:
///
/// - [transformClass] — every emitted archetype class (entity / value / state /
///   intent / union variant);
/// - [transformUnionRoot] — a sealed `@ZorphyUnion` root, in addition to
///   [transformClass];
/// - [transformPatch] — every emitted `<Name>Patch` class;
/// - [transformDescriptor] — every emitted `_<Entity>Descriptor` class;
/// - [extraLibraryDirectives] — directives a plugin contributes to the
///   generated library.
///
/// Every hook has an identity default, so a plugin overrides only what it
/// needs and an EMPTY [PluginRegistry] is byte-identical to the composer with
/// no plugin pipeline at all. Emission is 100% `code_builder` — a plugin
/// transforms [Spec]s and never concatenates source text.
library;

import 'package:code_builder/code_builder.dart';

import 'plugin_context.dart';

/// A third-party transform over the v3 emission pipeline.
///
/// Subclass [ZorphyPlugin] and override the hooks you need; every other hook
/// keeps its identity default.
abstract class ZorphyPlugin {
  /// Creates a plugin. Constant so a registry can hold `const` plugins.
  const ZorphyPlugin();

  /// Transforms one emitted archetype class. The default is the identity.
  Class transformClass(Class spec, PluginContext context) => spec;

  /// Transforms a sealed `@ZorphyUnion` root, after [transformClass].
  ///
  /// The default is the identity. A plugin that only cares about unions
  /// overrides this and leaves [transformClass] alone.
  Class transformUnionRoot(Class spec, PluginContext context) => spec;

  /// Transforms one emitted `<Name>Patch` class. The default is the identity.
  Class transformPatch(Class spec, PluginContext context) => spec;

  /// Transforms one emitted `_<Entity>Descriptor` class.
  ///
  /// The default is the identity.
  Class transformDescriptor(Class spec, PluginContext context) => spec;

  /// Directives a plugin contributes to the generated library for [context].
  ///
  /// The default contributes nothing. Directives from every plugin are
  /// concatenated in registry order.
  List<Directive> extraLibraryDirectives(PluginContext context) =>
      const <Directive>[];
}

/// An ordered set of [ZorphyPlugin]s applied as one pipeline.
///
/// The registry folds each hook across its plugins in order, so plugin N sees
/// the spec plugin N-1 produced. An empty registry is the identity at every
/// seam — the composed output is byte-identical to the composer with no
/// registry (issue #386 acceptance).
final class PluginRegistry {
  /// The plugins, applied in order.
  final List<ZorphyPlugin> plugins;

  /// Creates a registry over [plugins].
  const PluginRegistry([this.plugins = const <ZorphyPlugin>[]]);

  /// Whether this registry carries no plugins — the identity pipeline.
  bool get isEmpty => plugins.isEmpty;

  /// Folds [transformClass] across every plugin.
  Class transformClass(Class spec, PluginContext context) {
    var result = spec;
    for (final plugin in plugins) {
      result = plugin.transformClass(result, context);
    }
    return result;
  }

  /// Folds [transformUnionRoot] across every plugin.
  Class transformUnionRoot(Class spec, PluginContext context) {
    var result = spec;
    for (final plugin in plugins) {
      result = plugin.transformUnionRoot(result, context);
    }
    return result;
  }

  /// Folds [transformPatch] across every plugin.
  Class transformPatch(Class spec, PluginContext context) {
    var result = spec;
    for (final plugin in plugins) {
      result = plugin.transformPatch(result, context);
    }
    return result;
  }

  /// Folds [transformDescriptor] across every plugin.
  Class transformDescriptor(Class spec, PluginContext context) {
    var result = spec;
    for (final plugin in plugins) {
      result = plugin.transformDescriptor(result, context);
    }
    return result;
  }

  /// Concatenates [extraLibraryDirectives] across every plugin, in order.
  List<Directive> extraLibraryDirectives(PluginContext context) => <Directive>[
    for (final plugin in plugins) ...plugin.extraLibraryDirectives(context),
  ];
}
