# Cycle Log — 1189: pristine base green

Append-only evidence. One entry per red-green-refactor cycle.

Base repair for the blocked merge of arrrrny/zorphy#1189: `master` was red
with pre-existing release-gate failures, which blocks every pull request.

---

## Cycle 1 — the module ceiling was breached by the patch wire stage

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `Actual: ['zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart: 405']`
    (`#1026 decomposes the nine monoliths to <= 350 LOC per file; these grew back`)

**GREEN step.** Moved the two shape-discriminated delta decode bodies out of
`wire_stage_encode.dart` into the existing `method_helpers.dart` part as
`_listDeltaDecode` / `_mapDeltaDecode`. The emitted strings are byte-identical;
the two call sites forward the same arguments. `wire_stage_encode.dart` is now
346 LOC and `method_helpers.dart` 170 LOC, both under the 350 ceiling.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart test/release/dependency_constraints_unchanged_test.dart test/release/tdd_backfill_completeness_test.dart`
  → `00:00 +6: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/wire_codec_table_evaluated_test.dart test/emission/polymorphic_patch_emitter_test.dart`
  → `00:04 +14: All tests passed!`

---

## Cycle 2 — six modules over the ceiling and a hidden wire interface recorded (issue #1297)

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart`
  → `+0 -1: Some tests failed.`
  - `Actual: ['zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart: 352', '…/resolve_phases.dart: 407', '…/resolver_type_helpers.dart: 554', '…/node_reader_fields.dart: 412', '…/resolver_graph_checks.dart: 415', 'zorphy/lib/src/parser/polymorphic_ir/node_ir.dart: 357']`
- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart`
  → `+14 -1`
  - `Expected: not contains 'Hidden'` / `Actual: Set:['Hidden']`
    (`wire interface codecs of an imported generated root a hidden interface keeps the native fallback`)

**GREEN step (no behavior change except the hidden-interface refusal).**

1. Relocated code between EXISTING parts (no new sources, no mutation-scope
   change): wire-recovery helpers out of `resolver_type_helpers` into
   `node_reader_wire_types`, the E007 index block into `_checkIndexes`, the
   digest-identity check into `resolve_finalize`, field/annotation reads out of
   `node_reader_fields` into `resolver_value_helpers`, and `digests` into a
   `ZorphyNodeDigest` extension beside `ZorphyFieldIr`. Every module of the
   nine monoliths is now <= 350 LOC (largest: 347).
2. `_unresolvedWireTypes` now refuses a written type whose single wire
   interface the consuming library cannot see (hidden/shadowed), exactly as
   `_unresolvedWireInterfaceCodecs` already did; the native fallback is kept.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart` → `+1: All tests passed!`
- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_fields_test.dart` → `+15: All tests passed!`
- `cd zorphy && dart analyze --fatal-infos` (after CI's `prepare` codegen) → `No issues found!`
- `scripts/test_slices.sh --package zorphy --keep-going -- test/parser/hierarchy_resolver test/parser/polymorphic_ir test/parser/hierarchy_resolver_test.dart test/parser/polymorphic_ir_test.dart`
  → `+78: All tests passed!`, `+48 -1` (one 30s timeout that passes alone: `dart test -j 2 test/parser/hierarchy_resolver_test.dart` → `+16: All tests passed!`, the #1290 host-speed flake), `+46: All tests passed!`
- `cd zorphy && dart test -j 2 test/mutation_scope_inventory_test.dart` → `+12: All tests passed!`
