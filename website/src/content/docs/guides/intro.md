---
title: Getting Started
---

Zorphy turns small, readable Dart definitions into fully featured, immutable data classes. You describe the fields and the archetype. Zorphy generates constructors, equality, the wire codecs, patch helpers, a reflection-free descriptor, and more.

## Install

Add the annotation package as a regular dependency and the generator plus
build_runner as dev dependencies, then run the build:

```yaml
# pubspec.yaml
dependencies:
  zorphy_annotation: ^3.11.8

dev_dependencies:
  zorphy: ^3.11.8
  build_runner: ^2.17.1
```

If your code keeps a `@JsonKey` annotation or generates an enum with wire names
(`zorphy enum` members written `member:wire`), also add `json_annotation` to
your own dependencies and import it where the annotation is used:
`zorphy_annotation` no longer depends on or re-exports it (#1027).

```bash
dart pub get
dart run build_runner build   # generates one colocated <library>.zorphy.dart per library
```

The generator reads your `@ZorphyEntity` / `@ZorphyValue` annotations and emits
the concrete class beside each input library — no `--delete-conflicting-outputs`
(build_runner 2.17 removed it). The examples in this repo use the same setup.

## A minimal entity

```dart
@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

You get:

- A concrete `User` class with a constructor.
- `==`, `hashCode`, `toString`.
- The wire codecs `toWire` / `fromWire`.
- A patch class `UserPatch` (`diff` / `apply` / `compose` / `invert`).

## What to explore next

- Feature tour: see what the generator can produce.
- [Migrating v2 → v3](https://github.com/arrrrny/zorphy#migrating-v2--v3): the codemod and the side-by-side table.
- Examples: each page mirrors a repo example with short, practical notes.
