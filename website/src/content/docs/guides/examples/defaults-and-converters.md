---
title: Defaults and Converters
---

This page shows how v3 expresses default values and how custom wire shapes are
handled at the trust boundary.

In v3 `@JsonKey` is supported for per-field wire names and defaults when you
import it from `package:json_annotation/json_annotation.dart` yourself and
declare `json_annotation` in your dependencies (`zorphy_annotation` no longer
re-exports it, #1027); `@ZorphyField(wireName: ...)` from `zorphy_annotation`
declares a wire name without that extra dependency. Default values are also
read from constructor parameter defaults. Custom conversions happen at the wire boundary
through the codec parameters of a generic archetype (see
[Generics](./generics.md)).

## Default values

A constructor parameter default supplies the value the generated constructor
uses when the argument is omitted:

```dart
@ZorphyValue()
abstract class $TreeNode {
  String get value;

  const $TreeNode();

  List<$TreeNode>? get children;
  Duration get timeout => const Duration(seconds: 5);
}
```

```dart
// The generated constructor reads defaults from constructor parameters:
@ZorphyValue()
abstract class $Options {
  const $Options({this.timeout = const Duration(seconds: 5)});
  Duration get timeout;
}
```

A getter initializer (`Duration get timeout => …;`) is ordinary Dart and does
**not** by itself supply a generated-constructor default — declare the default
on a constructor parameter (`this.timeout = …`) for that.

## Custom converters

The generated `fromWire` validates each field's wire shape first: a value whose
shape does not match the field's Dart type becomes a `FieldViolation` and
decoding returns a `BoundaryErr`, so the raw value is never handed back for you
to map after `fromWire`. A field's wire shape must therefore match its Dart
type. When a field needs a custom shape, model it as a generic archetype and
own the conversion with the `toWire` encoder / `fromWire` decoder you pass at
the boundary (see [Generics](./generics.md)).
