---
sidebar_position: 1
title: Getting Started
---

Zorphy turns small, readable Dart definitions into fully featured, immutable data classes. You describe the fields and the archetype. Zorphy generates constructors, equality, the wire codecs, patch helpers, a reflection-free descriptor, and more.

## Install

Add the annotation package and generator to your pubspec, then run build_runner. The examples in this repo use the same setup.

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
- [Migrating v2 → v3](https://github.com/arrrrny/zorphy#v3-migration): the codemod and the side-by-side table.
- Examples: each page mirrors a repo example with short, practical notes.
