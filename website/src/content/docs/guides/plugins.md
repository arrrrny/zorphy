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

Pass the plugin registry through the build so the composer routes every emitted
class through it — a union root through `transformUnionRoot`, patches through
`transformPatch`, descriptors through `transformDescriptor`, everything else
through `transformClass`. An empty or null registry is the identity, so plain
builds are byte-identical with no plugins configured.

## When to use a plugin

- You need a generated change the emitter does not model (a custom annotation
  on every patch, an extra static member).
- You want the customization in one reviewable class rather than copy-pasted per
  consumer.

Prefer a plugin over forking the emitter: the emitter stays the single source
of the v3 surface, and the plugin is the explicitly-opted-in layer on top.