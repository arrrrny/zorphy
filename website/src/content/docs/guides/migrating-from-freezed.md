---
sidebar_position: 4
title: Migrating from Freezed
---

# Migrating from Freezed

`zorphy_migrator` is a codemod that converts freezed model classes to
zorphy using resolved AST analysis — not regex — so union variants,
generics, defaults, and renames are handled correctly. It emits v3 archetypes.

## Usage

```bash
dart pub global activate zorphy_migrator
# or add it as a dev dependency and: dart run zorphy_migrator ...

zorphy_migrator migrate lib/ --dry-run                    # preview unified diff (default)
zorphy_migrator migrate lib/ --apply --report MIGRATION.md
zorphy_migrator migrate lib/ --apply --fail-on-manual     # CI: exit 1 if anything needs a human
```

Exit codes: `0` = the run completed (this is **not** proof of a clean
migration — a run with manual items still exits `0` unless `--fail-on-manual`
is set), `1` = manual items need attention **or** Dart files were found but no
`@freezed` / `@ExchangeableObject` models were detected (a wrong-scope
invocation), `2` = analysis error.

## What gets converted

| freezed construct | zorphy v3 output |
| --- | --- |
| `@freezed class Foo with _$Foo { const factory Foo({...}) = _Foo; }` | `@ZorphyEntity(principalKey: #id) abstract class $Foo { ... }` (or `@ZorphyValue()` when `id`-less) |
| Union `factory Foo.ok(T v) = Ok;` | `@ZorphyUnion()` base + `$Ok implements $Foo` variants |
| freezed JSON factory constructor | the v3 wire codecs (`toWire` / `fromWire`) — no toggle |
| `@Default(expr)` | `@JsonKey(defaultValue: expr)` on the getter |
| Field types referencing other migrated classes | rewritten to `$`-prefixed form (`List<CartItem>` → `List<$CartItem>`) |

## What is NOT converted (always reported, never dropped)

- `@unfreezed` mutable classes — zorphy is immutable-first
- Custom getters/methods in the class body
- Non-factory constructors and asserts
- `@Default` expressions that reference their own field

Every skipped construct appears in the report with `file:line` and a
reason. The tool never deletes your files.

## After `--apply`

The report tail walks you through it:

1. Remove `freezed` / `freezed_annotation` from pubspec; add `zorphy`
   (dev) + `zorphy_annotation`. The migrator rewrites class spans but leaves
   `import` directives untouched, so add `import 'package:zorphy_annotation/zorphy_annotation.dart';`
   to every converted library — a file that imported only
   `freezed_annotation` cannot resolve `@ZorphyEntity` / `@ZorphyValue` until
   you do.
2. Delete `*.freezed.dart` files and any hand-written `part` directive for
   them — v3 emits one colocated `<library>.zorphy.dart` shared part beside
   each input library (plain `build_to: source` output; there is no mirror
   tree under `lib/_br_/`).
3. Replace `when`/`map` calls with Dart 3 `switch` expressions on the
   sealed base.
4. Resolve any `@unfreezed` models the migrator reported and skipped **before**
   removing the Freezed dependencies — a skipped model still needs
   `freezed_annotation` and its generated part to analyze. During a partial
   migration, retain those dependencies and generated files until every
   affected model is migrated.
5. Run `dart run build_runner build` (no `--delete-conflicting-outputs` —
   build_runner 2.17 removed it), then `dart analyze`.
