---
title: Plugins
---

A `ZorphyPlugin` is an opt-in post-processing hook over the emitted classes.
When you register a plugin registry, every emitted class passes through the
plugin pipeline before it is written — so codegen-level customization (a
custom annotation, an extra member, a renaming) lives in one place instead of
forking the generator.

## The plugin surface

`ZorphyPlugin` declares one hook per class kind (each defaults to identity, so a
subclass only overrides what it needs):

| Hook | Applies to |
| --- | --- |
| `transformClass` | every emitted class |
| `transformUnionRoot` | a union root |
| `transformPatch` | every emitted `<Name>Patch` |
| `transformDescriptor` | every emitted descriptor |

```dart
import 'package:zorphy/zorphy.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

class UpperSnakePlugin extends ZorphyPlugin {
  @override
  Class transformPatch(Class spec, PluginContext context) => spec
    ..name = spec.name.replaceAll('Patch', 'PatchX');
}
```

(Use the real `code_builder` `Class` API in your plugin — the snippet shows the
hook signatures.)

## Registering a registry

The registry is the builder's FIRST ARGUMENT, not a build option: both
`zorphyBuilder` and `zorphyBuilderWithPlugins` reject a non-empty
`BuilderOptions.config`, so `build.yaml` cannot hand the composer a registry
(the stock builder would get a null one). To route every emitted class through
a registry — a union root through `transformUnionRoot`, patches through
`transformPatch`, descriptors through `transformDescriptor`, everything else
through `transformClass` — a consumer registers its own builder whose factory
supplies the registry, mirroring zorphy's own builder entry:

```yaml
# consumer build.yaml — mirrors zorphy's builder entry, with the
# registry-supplying factory instead of the stock one
builders:
  zorphy_with_plugins:
    target: "my_package"
    import: "package:my_package/build.dart"
    builder_factories: ["zorphyWithPlugins"]
    build_extensions: { ".dart": [".zorphy.dart"] }
    auto_apply: dependents
    build_to: source
```

The factory lives in the consumer's package and returns
`zorphyBuilderWithPlugins(registry, options)`, constructing the `PluginRegistry`
from the plugin classes where the code is — `build.yaml` cannot serialize a
registry, so the factory closes over it. Register that factory under a distinct
builder key with the same `.zorphy.dart` output extension and `build_to: source`,
mirroring zorphy's own `zorphy` entry, and the composer routes every emitted
class through the registry.

An empty registry is the identity, so a build with no plugins is byte-identical
to the plain `zorphyBuilder`; a null registry (stock `zorphyBuilder`) behaves
the same. The plugin API itself (`ZorphyPlugin.transformPatch`,
`PluginRegistry`) is real — what was not achievable was passing the registry
through build options.

## When to use a plugin

- You need a generated change the emitter does not model (a custom annotation
  on every patch, an extra static member).
- You want the customization in one reviewable class rather than copy-pasted per
  consumer.

Prefer a plugin over forking the emitter: the emitter stays the single source
of the v3 surface, and the plugin is the explicitly-opted-in layer on top.