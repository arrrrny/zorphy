---
feature: 142-v3-0-0-refactor
branch: feat/issue-392
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: 5870a52
updated_at: 5870a52
suite_baseline: green
---
# Test List — 142: v3.0.0 zero-preset archetypes + colocated shared part (brownfield)

Backfilled brownfield (issue #392, scope B). States: `DONE` (credited with a
real asserting test), `BASELINE` (characterization of existing behavior),
`TODO` (no test → a behavior for the next cycle). The honest test-first
classification is in `tdd/verification.md` (LIKELY, not PROVEN).

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | An agent reading only spec+ledger+AGENTS.md meets no contradictory v3 contract | SC-1 | characterization | BASELINE | `test/release/v3_spec_consistency_test.dart` |
| A2 | The shared-part cache test is green (one colocated `.zorphy.dart` per library) | SC-2 | example | DONE | `test/parser/shared_part_builder_cache_test.dart` |
| A3 | `dart analyze` is clean across the workspace | SC-3 | example | DONE | CI `analyze` job |
| A4 | Existing shared-part, migration, analyzer-14, release-guard tests stay green | SC-4 | example | DONE | CI `test` job |

## Inner loop: unit behaviors

### `zorphy/lib/src/shared_part_builder.dart`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U1 | Emits exactly one `<library>.zorphy.dart` per library, plain `build_to: source` | FR-1 | example | DONE | `test/parser/shared_part_builder_cache_test.dart` |
| U2 | Same-package import closure resolves cross-library bases into superTypes/extends | FR-4 | example | DONE | `test/generation/cross_entity_reference_test.dart` |
| U3 | Bounded resolution caches (retained IR graphs + parsed libraries capped/cleared) | NFR-2 | example | DONE | `test/parser/shared_part_builder_cache_test.dart` (cache lifetime) |
| U4 | Emission is local-node scoped (own topmost kept node + input-local descendants) | FR-5 | example | DONE | `test/emission/**` |

### `zorphy_annotation/lib/src/archetypes.dart`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U5 | Exactly one zero-preset archetype per class; no preset/`generate*` toggle | FR-3 | example | DONE | `test/release/archetype_zero_toggle_gate_test.dart` |
| U6 | Runtime semantics preserved (copyWith, equality, patch, boundary codec, mock) | FR-2 | example | DONE | `test/runtime/**` (111 tests) |

### `zorphy/lib/src/cli` (EntityTemplateGenerator)

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U7 | CLI `create` writes `part '<library>.zorphy.dart';` (`sharedPartUri`) | FR-6 | example | DONE | `test/cli/**` |
| U8 | Output is deterministic, `dart_style`-formatted, carries `// ignore_for_file` | NFR-1 | example | DONE | `test/emission/json_alias_golden_test.dart` + format gate |

## Lib-only feature backfill (issue #392, scope B)

The ~16 lib-only commits below landed test-after (no RED cycle-log record).
Each row is `DONE` only because the named test file exists and asserts the
behavior; the honest LIKELY classification is in `tdd/verification.md`.

| id | feature (issue) | state | test |
|----|-----------------|-------|------|
| L1 | #176 — drop legacy v2 presets / `generate*` toggles | DONE | `test/release/archetype_zero_toggle_gate_test.dart` |
| L2 | #181 — v3 patch algebra primitives (compose/invert/diff) | DONE | `test/runtime/patch_algebra_property_test.dart` |
| L3 | #187 — `ZorphyBoundaryResult<T>` + `FieldViolation` pointer paths | DONE | `test/emission/generic_boundary_codec_test.dart` |
| L4 | #215 — enum wire encode/decode on the patch path | DONE | `test/generation/enum_wire_boundary_test.dart` |
| L5 | #301 — `<Entity>Fields` registry erases entry value types | DONE | `test/golden/archetype_composer_golden_test.dart` |
| L6 | #303 — `ZorphyNested` predicate projection through a field | DONE | `test/runtime/nested_and_collection_patch_test.dart` |
| L7 | #309 — colocated `<library>.zorphy.dart`, retire `_br_/` mirror tree | DONE | `test/parser/shared_part_builder_cache_test.dart` |
| L8 | #310 — `fromJson`/`toJson` aliases over `fromWire`/`toWire` | DONE | `test/emission/json_alias_golden_test.dart` |
| L9 | #313 — enum wire support at boundary codec + MockData | DONE | `test/generation/enum_collection_wire_test.dart` |
| L10 | #317 — enum wire support for collections and intents (review) | DONE | `test/generation/enum_wire_boundary_test.dart` |
| L11 | #319 — wire-capability matrix drift gate | DONE | `test/release/wire_capability_matrix_test.dart` |
| L12 | #337 — ban `Impl` class/file names | DONE | `test/audit/class_name_convention_test.dart` |
| L13 | #347 — smart-merge module public export restored (surface retired by #1027) | DONE | `test/release/v2_residue_absence_test.dart` |
| L14 | #351 — analyzer 13 compat leg dropped from CI | DONE | `test/release/sdk_floor_alignment_test.dart` |
| L15 | #358 — `lib/src` tree-diff release guard | DONE | `test/release/lib_src_tree_diff_guard_test.dart` |
| L16 | #368 — remaining source emitters on code_builder | DONE | `test/audit/source_emitter_stringbuffer_audit_test.dart` |

## Invariants and edge cases still to place

- A lib-source mutation is caught only by the proof layer (emission), not the
  runtime scope — the structural reason mutation is scoped + baselined (C).
- `contains`-style assertions on emitted source are mutation-blind; one
  evaluated assertion per matrix row is the ongoing counterweight (C).

## Out of scope

- Reintroducing presets or feature flags: rejected design (see spec "Superseded design").
- Analyzer 13 support: retired (NFR-3).

## Verification commands

Copied from `.specify/memory/tdd-profile.md`:

- Single test: `dart test -n "<name>" <file>`
- Full suite: `dart test`
- Mutation (scoped): `dart test test/runtime && dart run mutation_test --test-directory test/runtime --mutate "<files>"`