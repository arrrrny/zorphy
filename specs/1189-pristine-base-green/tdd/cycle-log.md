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

## Cycle 2 — master green: stale diagnostic contracts, the module ceiling, a macOS path

`master` was red on five independent checks, each pre-existing and repaired
surgically with no behavior change.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/release/module_size_test.dart`
  → `+0 -1: Some tests failed.`
  - `Actual: ['zorphy/lib/src/parser/hierarchy_resolver/resolve_phases.dart: 407', 'zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart: 352', 'zorphy/lib/src/parser/hierarchy_resolver/resolver_graph_checks.dart: 415', 'zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart: 554', 'zorphy/lib/src/parser/hierarchy_resolver/node_reader_fields.dart: 412', 'zorphy/lib/src/parser/polymorphic_ir/node_ir.dart: 357']`

- `cd zorphy && dart test test/runtime/hierarchy_resolver_evaluated_test.dart --plain-name 'indexes (issue #996) each index shape reports its own E007 and a valid one is silent'`
  → `+0 -1: indexes (issue #996) each index shape reports its own E007 and a valid one is silent [E]`
  - `Expected: contains 'does not declare'`
  - `Actual: 'UnknownFieldRoot index "missing" names "missing", which is not a declared instance field --> fix: add the field/getter or remove it from the index'`

- `cd zorphy && dart test test/runtime/polymorphic_ir_evaluated_test.dart --plain-name 'diagnostic codes preserve their stable order and names'`
  → `+0 -1: diagnostic codes preserve their stable order and names [E]`
  - the expected list ended at `e008DuplicateWireKey`, `lintNoBoolFlags`; the enum also carries `e009InvalidIntentIdentity` and `e010RedactedInDigest`

- `cd zorphy && dart test test/runtime/hierarchy_resolver_evaluated_test.dart --plain-name 'diagnostics canonical intent types produce no payload diagnostics'`
  → `+0 -1: diagnostics canonical intent types produce no payload diagnostics [E]`
  - `Actual: [... ZORPHY_E004 for '$Safe' field "o" (Object), "onull" (Object?), "dyn" (dynamic), "raw" (Map), "l" (List) ...]`

- `cd zorphy && dart test test/release/gate_detached_test.dart --plain-name 'an explicit package checkout is the engine and is passed absolute'`
  → `+0 -1: an explicit package checkout is the engine and is passed absolute [E]`
  - `Actual: '...run /private/var/folders/.../zuraffa_ci/bin/zci.dart run --cwd ...'`
  - `Which: does not contain 'run /var/folders/.../zuraffa_ci/bin/zci.dart run --cwd'`

- `cd zorphy && dart test test/parser/hierarchy_resolver/node_reader_fields_test.dart`
  → `+0 -1: wire interface codecs of an imported generated root a hidden interface keeps the native fallback [E]`
  - `Expected: not contains 'Hidden'` / `Actual: Set:['Hidden']`

- `cd zorphy && dart test test/release/tdd_backfill_completeness_test.dart`
  → `+0 -1: every specs/*/ carries a tdd/test-list.md [E]`
  - `Actual: ['1272-imported-intent-payloads', '1275-nested-index-field-union']`

**GREEN step.**

- Module ceiling: moved the wire-recovery and written-text helpers out of
  `resolver_type_helpers.dart` into `node_reader_wire_types.dart` /
  `resolver_value_helpers.dart`, `_typeText` into the value helpers,
  `_checkIntentDigestIdentity` into `resolve_finalize.dart`, the E007 index
  block of `_resolveSubtree` into `_checkIndexes`, the field/annotation reads
  out of `node_reader_fields.dart`, and `digests` into a `ZorphyNodeDigest`
  extension beside `ZorphyFieldIr`. Every part of every named module is now
  <= 350 LOC.
- Stale contracts: the E007 expectations match the shipped messages
  (`is not a declared instance field`, `malformed component`), the diagnostic
  code list names `e009InvalidIntentIdentity`/`e010RedactedInDigest`, and the
  `$Safe` fixture keeps only canonical types with the top-type/raw cases moved
  to a new `$Unsafe` intent that must be rejected.
- macOS path: `gate_detached_test` resolves the checkout before comparing, so
  the `/var` -> `/private/var` symlink is not read as a gate defect.
- Hidden interface: the #1272 contract is asserted instead of the pre-#1272
  shape — the hidden adapter is never recorded as a codec, while the union root
  itself stays a nested wire node (the native fallback the test is named for).
- Backfill: added `specs/1272-imported-intent-payloads/tdd/test-list.md` and
  `specs/1275-nested-index-field-union/tdd/test-list.md`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/release` → `+382 ~2: All other tests passed!`
- `cd zorphy && dart test test/runtime/hierarchy_resolver_evaluated_test.dart`
  → `+52: All tests passed!`
- `cd zorphy && dart test test/parser/hierarchy_resolver/node_reader_fields_test.dart`
  → `+15: All tests passed!`
