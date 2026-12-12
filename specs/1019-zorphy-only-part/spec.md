# Feature Specification: Zorphy emits `.zorphy.dart` exclusively

**Issue:** [arrrrny/zorphy#1019](https://github.com/arrrrny/zorphy/issues/1019)
**Fixes:** [arrrrny/zuraffa#2433](https://github.com/arrrrny/zuraffa/issues/2433)
**Status:** implemented

## Problem

`zorphy` claimed BOTH `.zorphy.dart` and `.g.dart` in its builder
`build_extensions` (and disabled `source_gen|combining_builder` to keep that
claim uncontested). A library that also runs json_serializable / riverpod /
freezed therefore had two generators fighting over one `.g.dart` output.

## Requirements

1. `zorphy/build.yaml` claims `.zorphy.dart` only, and no longer disables
   `source_gen|combining_builder`.
2. `shared_part_builder.dart` writes `.zorphy.dart` only.
3. `zorphy create` scaffolds `part '<name>.zorphy.dart';`; `project_validator`
   treats it as the sole Zorphy generated part.
4. The v2→v3 codemod decides `.g.dart` ownership from the AST (Trap 11):
   - no Zorphy archetype in the file → `.g.dart` untouched;
   - Zorphy archetype and no `.zorphy.dart` part:
     - no other codegen annotation → rewrite `.g.dart` to `.zorphy.dart`;
     - another codegen annotation (`@JsonSerializable`, `@riverpod`,
       `@freezed`, `@RealmModel`) → insert `.zorphy.dart`, keep `.g.dart`.
5. Regression coverage proving a library with BOTH zorphy and
   json_serializable has zero conflicting outputs.

## Acceptance criteria

- [x] `build_extensions` carries zero `.g.dart` entries.
- [x] `zorphy create` emits `part '<name>.zorphy.dart';`.
- [x] The codemod handles pure-Zorphy (rewrite) and coexisting (insert) files.
- [x] Paired tests, `dart analyze`, `dart format --set-exit-if-changed` and
      `dart test -j 2` pass on the touched slices.
