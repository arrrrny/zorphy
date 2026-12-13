# Spec 1042 — the ten surviving mutants of the 100% gate

CI run [49064739574](https://github.com/arrrrny/zorphy/actions/runs/49064739574)
reported ten undetected mutants, all pre-existing on `master` (none introduced by
the blocked PR #1042). `mutation_test` does not classify equivalent mutants, so
each survivor is one of two things (`AGENTS.md` rule 8, referred to as rule 14 in
the fleet's numbered list): a **missing assertion** — write it — or **code that
makes the change unobservable** — reshape the source until it is not. Neither
answer is an exclusion.

This spec carries nothing but test coverage plus the one reshape:

1. **Nothing asserts a deprecation notice's text.** The `@Deprecated` messages on
   `Patch`, `MergeMode` and `MergeOrchestrator` are a release plan made visible
   to consumers (replacement + removal version). A message is not reachable at
   runtime, so the pin is over the declaration's source: the block's string
   literals, asserted one by one so a drift names which half moved.
2. **Nothing asserts a patch-op hash.** `ListUpsert.hashCode` folds
   `(index, key, value)`; the mutant folds the value before the key.
3. **Nothing asserted the non-finite-double diagnostic.** The existing coverage
   only asserted the error's *type*; the message is the whole safety story.
4. **The `toWire` recursion bound was untestable by construction.** A default on
   an abstract declaration is never executed — every implementation carries its
   own — so mutating `64` to `-64` was unobservable. Reshaped: the number is now
   the public constant `zorphyWireMaxDepth`, referenced by the declaration and by
   the implementations that mirror it, so it can be asserted and a change to it
   is a deliberate contract edit.
5. **Nothing exercised the malformed-scalar branch of `@ZorphyIndex`.** The
   `&&`/`||` mutant is only observable where a non-symbol entry reaches the
   scalar branch (the list branch masks it with `symbol != null`).
6. **Nothing called `isComputedMember`.** Every emitter calls it; no test
   asserted its answer for a name the node does *not* compute.

## Scope

In scope: assertions in the suites the mutation scope's test ladder actually
runs (`zorphy/test/runtime`, `zorphy_annotation/test`), and the
`archetype_bases.dart` reshape. Out of scope: the mutation manifest, the backlog,
and any exclusion — no scope was widened, narrowed or excused.

Evidence: `tdd/cycle-log.md` holds the ten hand-applied RED/GREEN pairs;
`tdd/test-list.md` maps each behavior to the test that asserts it.
