---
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
| Sealed unions | ✅ `@ZorphyUnion()` + Dart 3 pattern matching | ✅ sealed classes + exhaustive `switch` (3.x) and `when`/`map` helpers |
| **Nested patch system** (partial updates of deep graphs) | ✅ `EntityPatch.diff(a, b).apply(target)` | ⚠️ deep-copy accessors (`copyWith`) since 3.2.5; no diff/patch algebra |
| **Filter/query descriptors** (`ZorphyField<E, T>` + `Entity.descriptor`) | ✅ | ❌ |
| **Three-way merge** (`changedPaths` / `conflictingPaths` / `compose`) | ✅ | ❌ |
| **changeTo conversions** between subtypes | ✅ | ❌ |
| Multiple interface inheritance with generics | ✅ | ❌ |
| Self-referencing types | ✅ | ✅ |
| Reflection-free, AOT-safe output (no `dart:mirrors`) | ✅ | ✅ |
| CLI + MCP server for scaffolding | ✅ | ❌ |

## Where freezed differs (honest notes)

- freezed's mixin pattern (`with _$Foo`) is applied to the annotated class; it
  can be a concrete class or an `abstract class` with the generated mixin.
  zorphy instead declares `abstract class $Foo` and generates a separate
  concrete `Foo`.
- freezed's `when`/`map` helpers, and (since 3.x) sealed classes with
  exhaustive Dart `switch`, are answered in zorphy by `@ZorphyUnion()` plus
  native exhaustive `switch` on the sealed base class.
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

@ZorphyEntity(principalKey: #value)
abstract class $Ok implements $Result { String get value; }

@ZorphyEntity(principalKey: #message)
abstract class $Err implements $Result { String get message; }

String describe(Result r) => switch (r) {
  Ok(:final value) => 'ok: $value',
  Err(:final message) => 'err: $message', // exhaustive — no default needed
};
```

### 3. Nested partial update

**freezed** can update a nested field with a deep-copy accessor (`copyWith`
chains, generated since 3.2.5); **zorphy**'s patch system composes a nested
sub-patch and applies it:

```dart
final patch = ProfilePatch.diff(before, after); // carries the nested address as a whole-value PatchValue.set (not a leaf sub-patch)
final updated = patch.apply(profile);
```

All zorphy examples are real, compilable code — see
`zorphy/example/lib/` in the repo.

## Migrating from freezed

Use the `zorphy_migrator` codemod — see the
[migration guide](./migrating-from-freezed/).
