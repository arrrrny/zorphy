# Phase 0 Research: Kill-Set Non-Regression Guard

## R1 — Source of per-file coverage

**Decision**: Consume the mutation xunit report mutation_test already emits
(per-`testcase` `classname` = scoped file, killed = has `<failure>`, undetected =
`<failure type="undetected">`), for both base and PR revisions.
**Rationale**: The reports are the gate's existing source of truth; re-deriving
coverage would duplicate the sweep. Per-file killed/total is directly countable.
**Alternatives**: Re-running mutation_test inside the guard (too slow, non-deterministic
under load); parsing HTML (fragile) — rejected.

## R2 — Kill-set assertion count

**Decision**: Count kill-set assertions per scoped file as the number of `test(` +
`expect(` occurrences in the test files that reference that production file, compared
base vs PR.
**Rationale**: A deletion of tests lowers this count even when survivors stay zero,
which is exactly the silent-reduction case (FR-003).
**Alternatives**: Counting only killed mutants (misses assertion deletions masked by
equivalent mutants) — rejected.

## R3 — Change detection / file identity

**Decision**: Use `git diff --name-only base...head` to get touched files; compare
coverage by repository path. A rename is a delete+add; coverage is compared by path so
a rename with unchanged coverage is not a regression.
**Rationale**: Deterministic, path-based identity (FR-008, edge case "rename").
**Alternatives**: Heuristic rename detection — unnecessary complexity.

## R4 — Equivalent-mutant simplification detection

**Decision**: A touched scoped file qualifies as a simplification when its mutant
TOTAL decreases base→PR AND its killed count does not increase the survivor set; the
guard reports it as "simplification", not a regression (FR-005).
**Rationale**: This is the only accepted proportional-reduction path; no allowlist.
**Alternatives**: Manual exemption list — forbidden by FR-009.

## R5 — Fail-closed behavior

**Decision**: If a touched scoped file has no base or PR report entry, fail with a
"missing coverage" finding (FR-007).
**Rationale**: A missing report is a gap, never an assumption (matches mutation_gate.sh).
**Alternatives**: Assume unchanged — rejected.

## R6 — Determinism

**Decision**: No timing, no host-load inputs; verdict is a pure function of the two
reports + changed-file list (FR-008, SC-005).
**Rationale**: AGENTS.md "deterministic CI assertions only".
**Alternatives**: None.
