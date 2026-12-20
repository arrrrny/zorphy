# TDD Test List — 1210: strict-inference-safe annotation constructors

Feature: the annotation forms `@ZorphyField(…)` / `@ZorphyIndex(…)` pass no
type arguments, so an unconstrained type parameter fell back to `dynamic` and a
consumer with `strict-inference: true` reported
`inference_failure_on_instance_creation` at every annotation site. An explicit
`Object?` bound (the same type set as no bound) makes the fallback the bound
instead. Backfilled from the spec's Acceptance section: this spec landed with
`tdd/cycle-log.md` only, and the repo's backfill-completeness gate requires a
test list beside it (issue #392, scope B).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | a bare `@ZorphyField(…)` instantiates both type parameters from their declared bound, not `dynamic` | `zorphy_annotation/test/zorphy_field_test.dart` (`a bare annotation instantiates both parameters from bounds`) | DONE |
| 2 | a bare `@ZorphyIndex(…)` instantiates `T` from its bound, not `dynamic` | `zorphy_annotation/test/zorphy_index_test.dart` (`a bare annotation instantiates T from its bound, not dynamic`) | DONE |
| 3 | the annotation forms analyze clean under `strict-inference: true` (`zorphy_annotation/analysis_options.yaml` enables it) | `dart analyze` in CI's analyze job, under the package's strict-inference options | DONE |
| 4 | the runtime contract is unchanged: descriptor accessors, wire metadata, index normalization and the `Object?`-typed registry all behave as before | `zorphy_annotation/test/zorphy_field_test.dart`, `zorphy_annotation/test/zorphy_index_test.dart` (the surrounding groups) | DONE |
| 5 | the committed public-API golden reflects the declared bounds | `zorphy_annotation/test/api_summary_golden_test.dart` | DONE |

## Not in this PR (named, not silently dropped)

- **Splitting the annotation from the runtime descriptor into two classes.**
  A breaking public-API change, not the minimal fix the bug asks for (the
  spec's Out of scope section names it).
