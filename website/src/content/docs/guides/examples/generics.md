---
title: Generics
---

From `generic_example.dart`, Zorphy supports generic archetypes. A generic class
carries its type arguments through the wire codecs: because the generator cannot
know how to serialize an open type parameter `T`, the codec is
**codec-parameterized** — `toWire` takes one encoder per type parameter and
`fromWire` takes one decoder per type parameter (dev.3, #272).

## Generic value

```dart
@ZorphyValue()
abstract class $Result<T> {
  bool get success;
  T? get data;
  String? get errorMessage;
}
```

## Codec-parameterized `toWire` / `fromWire`

A generic class gets one codec parameter per type parameter, in declaration
order. `toWire` routes every field that mentions `T` through the encoder you
supply; a nullable `T?` passes `null` through and never calls the encoder.
`fromWire` is static, re-declares the type parameter on the method, and merges
the decoder's field violations with the wrapper's own into one
`ZorphyBoundaryResult`.

```dart
final result = Result<String>(success: true, data: 'ok');

// toWire takes an encoder for T that returns a field map.
final wire = result.toWire((value, {depth = 0, maxDepth = 64}) => <String, Object?>{'data': value});

// fromWire is static, re-declares <T>, and takes a decoder that reads the same key.
final decoded = Result.fromWire<String>(
  wire,
  (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) => BoundaryOk<String>(raw['data'] as String),
);

// decoded is a ZorphyBoundaryResult<Result<String>>.
final value = decoded.getOrThrow();
```

## Multiple type parameters

Each type parameter gets its own codec parameter, in declaration order.

```dart
@ZorphyValue()
abstract class $CreateParams<T, P> {
  T get data;
  P? get params;
}

final params = CreateParams<int, String>(data: 1, params: 'k');

final wire = params.toWire(
  (data, {depth = 0, maxDepth = 64}) => <String, Object?>{'data': data}, // encoder for T (int)
  (p, {depth = 0, maxDepth = 64}) => <String, Object?>{'params': p}, // encoder for P (String)
);

final decoded = CreateParams.fromWire<int, String>(
  wire,
  (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) => BoundaryOk<int>(raw['data'] as int),
  (raw, {mode = ZorphyWireMode.tolerant, depth = 0, maxDepth = 64}) => BoundaryOk<String>(raw['params'] as String),
);
```

## Generic converters

A generic field whose type needs a custom shape is converted by the codec
parameter you pass — supply the type argument when you call `fromWire`, and the
matching encoder/decoder when you cross the wire boundary.

```dart
@ZorphyValue()
abstract class $ResultWithConverter<T> {
  bool get success;
  T? get data;
}
```

The decoder you pass to `fromWire` owns the conversion from the raw field map to
`T`; the encoder you pass to `toWire` owns the reverse.