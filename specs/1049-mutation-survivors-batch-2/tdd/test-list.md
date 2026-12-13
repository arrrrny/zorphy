# TDD Test List — 1049: the seventeen survivors of shards 6, 12 and 14

Feature: an assertion (or, for the three `canonical_json` depth mutants, a seam
to assert) that kills each of the seventeen mutants CI run 49064739574 reported,
without widening, narrowing or excluding any file's mutation scope. RED evidence
for the seventeen hand-applied pairs — plus the pre-fix SURVIVED measurement —
lives in `tdd/cycle-log.md`; the requirement they answer is `spec.md`.

## Acceptance behaviors → tests

Every suite below is reached by the scope's FIRST ladder leg
(`bash ../scripts/mutation_test_command.sh` → `dart test test/runtime`), which is
why this PR declares no new rung. `test/canonical_json_test.dart` is the rule-9
mirror for the one reshaped source; it runs the same shared body.

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | Only an `@ZorphyEntity`'s `@ZorphyIndex` is checked; an index on a plain class is ignored | `zorphy/test/runtime/project_validator_test.dart` (`only an @ZorphyEntity's indexes are checked`) | COMPLETE |
| 2 | A two-dot `<Entity>Fields.<f>.<f>` receiver resolves, and a look-alike does not (whole-condition polarity) | `zorphy/test/runtime/project_validator_test.dart` (`a two-dot receiver resolves …`) | COMPLETE |
| 3 | The same receiver's prefix comparison: `<Entity>Fields` is kept, `other` is dropped | `zorphy/test/runtime/project_validator_test.dart` (`a two-dot receiver resolves …`) | COMPLETE |
| 4 | A local variable shadows a same-named entity field, so a bare `price.equals` is not a query | `zorphy/test/runtime/project_validator_test.dart` (`a local variable shadows …`) | COMPLETE |
| 5 | A field declared on the concrete `<Name>` class satisfies an index as well as one on `$<Name>` | `zorphy/test/runtime/project_validator_test.dart` (`a field on the concrete entity class …`) | COMPLETE |
| 6 | A distinct component list is not reported as a repeated index component | `zorphy/test/runtime/project_validator_test.dart` (`a distinct component list …`) | COMPLETE |
| 7 | `--index` strips a `:unique` suffix as a flag, never as a component | `zorphy/test/runtime/entity_config_test.dart` (`a trailing :unique suffix is a flag`) | COMPLETE |
| 8 | A non-`unique` suffix stays a literal component with `unique == false` | `zorphy/test/runtime/entity_config_test.dart` (`a non-unique suffix stays a literal component`) | COMPLETE |
| 9 | A marker at index 0 (`:unique`) consumes the flag and leaves an empty, rejected list | `zorphy/test/runtime/entity_config_test.dart` (`a marker at index 0 consumes …`) | COMPLETE |
| 10 | A list with no colon sets no flag and does not slice a negative index | `zorphy/test/runtime/entity_config_test.dart` (`a bare component list sets no uniqueness flag`) | COMPLETE |
| 11 | The bare word `unique` with no colon is an ordinary component | `zorphy/test/runtime/entity_config_test.dart` (`the word unique with no colon …`) | COMPLETE |
| 12 | Components are trimmed and blanks dropped | `zorphy/test/runtime/entity_config_test.dart` (`components are trimmed and blanks are dropped`) | COMPLETE |
| 13 | A list of distinct components is accepted by the dedupe guard | `zorphy/test/runtime/entity_config_test.dart` (`a list of distinct components is accepted …`) | COMPLETE |
| 14 | `splitTypeArguments` keeps a parenthesised argument whole (`(` increments, `)` decrements) | `zorphy/test/runtime/canonical_json_survivors_test.dart` (`a parenthesised argument is one component`) | COMPLETE |
| 15 | `splitTypeArguments` returns the depth to zero after a closed generic (`>` decrements) | `zorphy/test/runtime/canonical_json_survivors_test.dart` (`a closed generic returns the depth to zero`) | COMPLETE |
| 16 | `splitTypeArguments` keeps a bracketed argument whole (`[` / `]` arms) | `zorphy/test/runtime/canonical_json_survivors_test.dart` (`a bracketed argument is one component`) | COMPLETE |
| 17 | A `part`/`part of` pair is one library: an archetype declared in a part is visible to an importer, so the subtype warning fires | `zorphy/test/runtime/migrate_v3_runner_test.dart` (`an archetype declared in a part is visible to an importer`) | COMPLETE |

## Source reshape (rule 8, not an exclusion)

`zorphy/lib/src/canonical_json.dart` — `_splitTypeArguments` became the public,
documented `splitTypeArguments`. Its depth counter is unobservable through
`hasCanonicalJsonForm` (3,316 fuzzed inputs, measured in `tdd/cycle-log.md` step
0), so the contract is asserted at the seam instead of excluding a file that
sweeps in milliseconds. The rule-9 mirror `zorphy/test/canonical_json_test.dart`
was added with it; both it and the sweep's `test/runtime` home run the one shared
body in `zorphy/test/support/canonical_json_test_suite.dart`.

## Not in this PR (named, not silently dropped)

- **A fourth ladder rung.** Measured unnecessary: all four paired suites already
  live in `test/runtime`, the tree leg 1 runs, and the verbatim leg-1 command
  detects a batch-2 mutant (`+1439 -2: Some tests failed`). A rung naming
  `test/cli/services/project_validator_test.dart` would re-run the same shared
  body for zero new coverage at ~8 s per survivor warm / ~32 s cold. The
  file→leg mapping is recorded as a comment in `zorphy/mutation-scope.xml`.
- **A whole-repo mutation sweep.** The machine runs at load 20-55 and a shard is
  hours; the seventeen hand-applied RED/GREEN pairs are the evidence. The CI gate
  re-sweeps the scope on the next run.
- **A new manifest entry or backlog change.** No scoped source was added or
  removed, and no exclusion or backlog entry was touched.
