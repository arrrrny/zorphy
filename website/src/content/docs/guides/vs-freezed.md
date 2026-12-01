---
sidebar_position: 3
title: Zorphy vs Freezed
---

# Zorphy vs Freezed

Both generate immutable data classes. Zorphy goes further — it is a full
**entity toolkit** with a nested patch system, filter/query descriptors,
three-way merge primitives, and an AI-agent CLI/MCP server.

| Capability | zorphy 3.0 | freezed 3.2.5 |
| --- | --- | --- |
| Immutable data classes | ✅ | ✅ |
| Wire codecs (`toWire` / `fromWire`) with boundary validation | ✅ | ✅ (JSON) |
| Sealed unions | ✅ `@ZorphyUnion()` + Dart 3 pattern matching | ✅ via `when`/`map` helpers |
| **Nested patch system** (partial updates of deep graphs) | ✅ `EntityPatch.diff(a, b).apply(target)` | ❌ manual deep-copy chains |
| **Filter/query descriptors** (`Field<E, T>` + `Entity.descriptor`) | ✅ | ❌ |
| **Three-way merge** (`changedPaths` / `conflictingPaths` / `compose`) | ✅ | ❌ |
| **changeTo conversions** between subtypes | ✅ | ❌ |
| Multiple interface inheritance with generics | ✅ | ❌ |
| Self-referencing types | ✅ | ✅ |
| Reflection-free, AOT-safe output (no `dart:mirrors`) | ✅ | ✅ |
| CLI + MCP server for scaffolding | ✅ | ❌ |

## Where freezed differs (honest notes)

- freezed's mixin pattern (`with _$Foo`) keeps the annotated class itself
  concrete; zorphy uses `abstract class $Foo` + a generated concrete `Foo`.
- freezed's `when`/`map` helpers are answered in zorphy by Dart 3's native
  exhaustive `switch` on the sealed base class.
- freezed's ecosystem is older and larger.

## Side by side

### 1. Simple data class

**freezed** declares a concrete class with a generated JSON factory and a
mixin; **zorphy** declares an abstract archetype and generates the concrete
class:

```dart
@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  String? get email;
}
```

### 2. Sealed union

**freezed** models a union as a concrete class with factory constructors routed
through `when`/`map` helpers; **zorphy** emits a real sealed hierarchy with
exhaustive Dart 3 `switch`:

```dart
@ZorphyUnion()
abstract class $Result {}

@ZorphyEntity()
abstract class $Ok implements $Result { String get value; }

@ZorphyEntity()
abstract class $Err implements $Result { String get message; }

String describe(Result r) => switch (r) {
  Ok(:final value) => 'ok: $value',
  Err(:final message) => 'err: $message', // exhaustive — no default needed
};
```

### 3. Nested partial update

**freezed** requires manual deep-copy chains to update a nested field;
**zorphy**'s patch system composes a nested sub-patch and applies it:

```dart
final patch = ProfilePatch.diff(before, after); // carries a nested AddressPatch
final updated = patch.apply(profile);
```

All zorphy examples are real, compilable code — see
`zorphy/example/lib/comparison/` in the repo.

## Migrating from freezed

Use the `zorphy_migrator` codemod — see the
[migration guide](./migrating-from-freezed/).
