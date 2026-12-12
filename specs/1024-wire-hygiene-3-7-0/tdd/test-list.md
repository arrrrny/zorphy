# TDD Test List — 1024: wire completeness + Layer 0 hygiene for 3.7.0

Feature: give `Set<T>` a boundary codec, remove `dynamic` from the canonical
intent allowlist, drop the `quiver`/`dartx` dependencies, and deprecate the v2
residue surfaces the 3.7.0 line stops claiming.

The oracle for the wire behavior is
`zorphy/test/release/wire_capability_matrix_test.dart` (AGENTS.md rule 5): a
field kind's behavior is asserted there once, across every consumption path.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `Set<T>` round-trips through a generated boundary codec: an omitted key falls back to the declared default, a tolerant array decodes with dedup, `toWire()` writes a sorted non-growable list ordered by `compareTo` over the element's serialized form, and a duplicate element is refused at the duplicate's own path | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 2 | The boundary classifier carries a `set` bucket, so `Set<T>` no longer falls through to the scalar catch-all | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 3 | The golden boundary emission for a `Set` field is byte-stable | `zorphy/test/golden/boundary_codec_golden_test.dart` | DONE |
| 4 | The canonical intent payload no longer admits `dynamic`; a non-JSON value is refused with a path-named diagnostic | `zorphy/test/release/wire_capability_matrix_test.dart` | DONE |
| 5 | `zorphy`'s dependency set no longer carries `quiver` or `dartx`, and the pin record says so | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | DONE |
| 6 | The v2 residue surfaces (`List_E`, `Opt`, `PatchBase`, `MergeMode`, `MergeOrchestrator`) are deprecated without a behavior change: the merge and runtime suites keep passing | `zorphy/test/runtime/list_e_evaluated_test.dart`, `zorphy/test/runtime/opt_e_evaluated_test.dart`, `zorphy/test/runtime/patch_algebra_evaluated_test.dart`, `zorphy/test/runtime/merge_orchestrator_test.dart`, `zorphy/test/merge_test.dart`, `zorphy/test/merge_public_api_test.dart` | DONE |
| 7 | A `Set` field is accepted by the archetype validator with the same rules as every other collection kind | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 8 | The 3.7.0 wire line is swept: `Set` boundary and patch emitters survive the mutation gate | `zorphy/mutation-scope.xml` + CI shards | PENDING |
