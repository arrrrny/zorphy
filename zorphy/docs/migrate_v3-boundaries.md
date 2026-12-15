# `migrate_v3` boundaries

What the v2 -> v3 AST codemod (`dart run zorphy:migrate_v3`, and the MCP tool
that shares its runner) converts automatically, and what it deliberately
leaves to the author. The source of truth is `lib/src/migration/`; this file
is the contract a user can read before pointing it at a tree.

## What it rewrites

- **Archetype annotations.** `@Zorphy` / `@Zorphy2` / `@ZorphySealed` become
  exactly one v3 archetype (`@ZorphyEntity(principalKey: #id)` for an
  `id`-bearing root, otherwise `@ZorphyValue()` or `@ZorphyUnion()`), and every
  v2 `preset:` / `generate*` argument is dropped.
- **Codec calls on Zorphy types.** `.fromJson(map)` -> `.fromWire(map)` (with a
  `// TODO(trust-boundary)` marker), `.toJson()` -> `.toWire()`, a consumed
  `fromWire` result gains `.getOrThrow()`, and a typed-instance `fromJson`
  receiver becomes the static `Type.fromWire(map)`. Scoped by receiver type:
  an unrelated serializer (`json_serializable`, `dart_mappable`, a hand-written
  helper) is untouched.
- **`@JsonKey` -> `@ZorphyField`.** `name:` becomes `wireName:`; `ignore:` is
  carried; every other option has no counterpart, so it is dropped and named
  in a `// TODO(zorphy-migrate)` comment above the annotation.
- **Stale part directives.** A v2 part pointing at a differently-named file is
  removed; the library's own `part '*.zorphy.dart';` is kept; `.g.dart`
  ownership is decided from the AST (Trap 11, #1019).
- **Stale `.zorphy.dart` files** are deleted under `--apply` only.

## `part of` files and their imports

A part file shares its library's imports and cannot declare its own. When a
`@JsonKey` survives the bridge in a part (for example on a top-level
declaration), the import `package:json_annotation/json_annotation.dart` is owed
by the **library**:

- The runner resolves a relative `part of 'user.dart';` against the part's
  directory. When that library is among the files being migrated, the import is
  inserted there (in directive order, never duplicated) and the TODO is removed
  from the part.
- A `part of 'package:...'` or a named `part of user;` cannot be resolved to a
  file of the tree, and a library outside the migrated set cannot be edited. In
  those cases the part keeps the TODO naming the import its library needs. That
  is the documented boundary: run the codemod over the library and its parts
  together to get the automatic move.

## Subtypes of generated archetypes

v3 emits a generated archetype as a `final` leaf or a `sealed` root /
intermediate, so a v2-legal `class StreamedResponse extends Response` may stop
compiling. The codemod **reports** it (`file:line:column`, the type, the
supertype, and both safe remediations) and does **not** rewrite it: whether the
subtype becomes a hierarchy member (its own archetype annotation) or stops
extending the archetype is a design decision only the author can make. An
annotated subtype is a hierarchy member and is not reported.

## What it never does

- It never edits generated output (`*.zorphy.dart`, `*.g.dart`) by hand.
- It never chooses an archetype for a class that carries none.
- It never guesses the receiver type of a codec call that lives outside the
  migrated tree: that call is left alone.
- It never deletes a `.zorphy.dart` file without `--apply`.
