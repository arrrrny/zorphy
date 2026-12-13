# Spec 1049 — the seventeen surviving mutants of shards 6, 12 and 14

CI run [49064739574](https://github.com/arrrrny/zorphy/actions/runs/49064739574)
left seventeen mutants undetected in the second batch the 100% gate reported
(the first ten landed in `specs/1042-mutation-survivors/`, PR #1048). All
seventeen are pre-existing on `master`; none was introduced by the PR the gate
blocked.

Four files carry them:

| File | Mutants |
| --- | --- |
| `zorphy/lib/src/cli/services/project_validator.dart` | 6 |
| `zorphy/lib/src/cli/models/entity_config.dart` | 7 |
| `zorphy/lib/src/canonical_json.dart` | 3 |
| `zorphy/lib/src/migration/migrate_v3_runner.dart` | 1 |

## What the measurement said

The brief for this batch said the asserting tests were not in the scope's
command ladder. **The measurement says otherwise, and the difference decides the
whole shape of this PR.** Every one of the four paired suites lives in
`test/runtime`, the tree the ladder's *first* leg runs:

| Source | Ladder home |
| --- | --- |
| `cli/services/project_validator.dart` | `test/runtime/project_validator_test.dart` (the shared body its rule-9 pair `test/cli/services/project_validator_test.dart` also runs) |
| `cli/models/entity_config.dart` | `test/runtime/entity_config_test.dart` |
| `canonical_json.dart` | `test/runtime/canonical_json_survivors_test.dart` |
| `migration/migrate_v3_runner.dart` | `test/runtime/migrate_v3_runner_test.dart` |

`scripts/mutation_gate.sh --emit-shard-config 6/16` shows shard 6 — which owns
`project_validator.dart` — carrying the same three legs as the manifest,
including `bash ../scripts/mutation_test_command.sh`. So leg 1 ran, and the
mutants still survived. With a mutant applied, the exact leg-1 command reports
`+1439 -2: Some tests failed`.

**The gap was a missing assertion, not a missing rung.** Adding a fourth
`<command>` for `test/cli/services/project_validator_test.dart` would re-run that
same shared body for zero new coverage, and would charge every survivor of legs
1–3 for it (~8 s per mutant warm, ~32 s cold — measured). AGENTS.md rule 13 asks
for the exact files a scoped file is graded by; rule 6's point is that the
command the manifest declares is what grades it. That command already exists, so
this PR declares no new rung and instead records the file→leg mapping as a
comment in `zorphy/mutation-scope.xml`.

## What was actually missing

1. **`IndexDefinition.parse` had no test at all.** The `--index` grammar
   (`field[,field…][:unique]`) is four interacting arms on
   `text.lastIndexOf(':')`, and six mutants live in the five-token condition that
   decides whether the suffix is a flag. Each arm is observable only through a
   distinguishing input: a marker at index 0 (`:unique`), a non-`unique` suffix
   (`:desc`), the bare word `unique`, and a list with no colon at all.
2. **The duplicate-component guard had no negative case.** `if (!seen.add(…))`
   negated twice rejects the *first* component, so only a test asserting that a
   distinct list is *not* reported can see it — the existing test used `[#id,
   #id]`, which reports either way.
3. **The validator's index checks had no coverage of their guards.** The
   `isEntity` gate, the `<Entity>Fields` two-dot receiver, the local-variable
   shadow set, the `<Name>`/`$<Name>` field owner, and the duplicate reporter
   each had a positive case only, or none.
4. **`_LibraryGroups.union` was never observed.** A union that only fires when
   the roots already match is a silent no-op, and every existing whole-tree test
   keeps the archetype and the subtype in *different* libraries. A `part`/`part
   of` pair is the one shape where the union is what makes an archetype visible.
5. **`canonical_json`'s depth counter was unobservable, by construction.** Every
   input containing `(` or `[` makes some type argument non-canonical, so a wrong
   depth count there never flips the predicate's answer — 3,316 fuzzed inputs
   over the depth alphabet (`<>()[] ,a String`, five prefixes) agreed exactly.
   Rule 8 says reshape, not exclude: the splitter is now the public seam
   `splitTypeArguments`, asserted directly — the same answer as the emitter's
   `callArguments(spec)` precedent.

## Scope

In scope: assertions in the suites the ladder's first leg already runs, the
rule-9 mirror for the one reshaped source, and the scope-XML comment.

Out of scope: the mutation backlog, any exclusion, any widening of the sweep,
and any new ladder rung — each of which the measurement shows is unnecessary.

No whole-repo sweep was run. Evidence: `tdd/cycle-log.md` holds the seventeen
hand-applied RED/GREEN pairs plus the pre-fix SURVIVED measurement;
`tdd/test-list.md` maps each mutant to the assertion that kills it.
