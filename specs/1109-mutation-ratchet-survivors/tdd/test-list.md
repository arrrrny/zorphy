# TDD Test List — 1109: survivors in the promoted batch

Feature: one assertion per surviving mutant, in the suite the mutation
ladder's first rung runs, without widening, narrowing or excluding any file's
mutation scope. RED evidence for the five hand-applied pairs lives in
`tdd/cycle-log.md`; the requirement they answer is `spec.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `principalKeyOf` is emitted for a scalar identity and absent for a composite one (`sections_b.dart:149`) | `zorphy/test/runtime/entity_descriptor_generator_test.dart` (`principalKeyOf is emitted for a scalar identity only`) | COMPLETE |
| 2 | An index name splits on `-` runs (`statics.dart:15`, `[^A-Za-z0-9]-`) | `zorphy/test/runtime/entity_descriptor_generator_test.dart` (`an index name camel-cases on every non-alphanumeric run`) | COMPLETE |
| 3 | An index name splits on `+` runs (`statics.dart:15`, `[^A+Za-z0-9]+`) | same | COMPLETE |
| 4 | An index name splits on `+` runs (`statics.dart:15`, `[^A-Za+z0-9]+`) | same | COMPLETE |
| 5 | An index name splits on `+` runs (`statics.dart:15`, `[^A-Za-z0+9]+`) | same | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A whole-repo sweep.** The machine is shared and the runtime suite is
  ~43 s per mutant; the five hand-applied RED/GREEN pairs are the evidence,
  exactly as the task requires. The scheduled ratchet re-sweeps the scope.
- **A manifest change.** Both files are already declared in
  `zorphy/mutation-scope.xml`; no entry, backlog line or exclusion was touched.
- **Tests in `zorphy/test/emission/` for these survivors.** They would be
  true and would grade nothing: the scope's ladder runs `test/runtime` for
  these files.
