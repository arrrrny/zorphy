# TDD Test List — 823: const-constructible concrete archetypes

Feature: when a `@Zorphy*` spec declares a `const` unnamed constructor, the
generated concrete class carries that constructor too — `const
ZfaRoute({required this.path, this.middleware = const <Type>[]});` beside the
snapshotting `ZfaRoute.fromTrusted({...})`. Field-formal parameters mean the
mirrored constructor never snapshots a collection, so it stays `const` and can
be used where Dart demands const: an annotation, a const default, a
const-evaluated field. `fromTrusted` is unchanged and keeps the defensive copy
at the boundary.

Companion to `specs/823-const-constructor-mirroring/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

All rows live in `zorphy/test/emission/issue_823_const_constructor_test.dart`.

| # | Behavior (issue #823 criterion) | Test | Status |
|---|---------------------------------|------|--------|
| 1 | A spec `const` UNNAMED constructor is mirrored: parameter names, order, requiredness and `constructorDefault` values | `named const constructor: names, requiredness and defaults` | DONE |
| 2 | `fromTrusted` is unchanged — every field still taken, non-nullable ones still `required`, collections still snapshot-assigned | `fromTrusted keeps its defensive snapshot alongside the const ctor` | DONE |
| 3 | A positional spec constructor mirrors as positional (required positional + optional positional with a default) | `positional const constructor mirrors required and optional positionals` | DONE |
| 4 | Opt-in by construction: a spec with no constructor at all emits no const constructor | `no spec constructor at all emits no const constructor` | DONE |
| 5 | A parameter list that omits a field emits none (an uninitialized `final` would not compile) | `a const constructor that omits a field emits none` | DONE |
| 6 | A parameter that names no field emits none (no storage to initialize; the spec's own transform is not reproducible) | `a parameter that names no field emits none` | DONE |
| 7 | Only the UNNAMED const constructor is mirrored — a `const` NAMED one is not | `a const NAMED constructor is not the unnamed one` | DONE |
| 8 | A non-`const` unnamed constructor is not mirrored | `a non-const unnamed constructor is not mirrored` | DONE |
| 9 | A fieldless class keeps exactly one `const X();` (no duplicate declaration) | `a fieldless spec keeps exactly one const constructor` | DONE |
| 10 | The generated code compiles and is usable where const is required: a `const` variable AND an annotation, under `dart analyze --fatal-infos` | `a caller can build it in a const context and as an annotation` | DONE |
| 11 | No regression in the emission/parser slice | `dart test -j 2 test/emission/ test/parser/` | DONE |
| 12 | No regression in the golden/audit, release-gate and contract/archetype slices | `test/golden test/audit`, `test/release`, `test/contract_test test/archetypes` | DONE |

## Notes

- The analyzer reports a field formal (`this.path`) and a plain parameter
  (`required String path`) under the same `element.name`, so row 6 is asserted
  with a parameter whose name is genuinely not a field (`text`, bound in the
  spec's own initializer list) — the shape a mirrored field-formal cannot
  reproduce.
- The generated surface for a spec that declares no const constructor is
  byte-identical to the base, which is why no committed golden needed an edit.
