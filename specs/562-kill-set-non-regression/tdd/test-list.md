# Test List: Kill-Set Non-Regression Guard

Behaviors derived from spec.md / plan.md. Each is a failing test before its implementation.

## Acceptance (outer)
- A1 (US1): deleting kill-set assertions for a scoped file → guard exit 1, names file + before/after (SC-001/002)
- A2 (US1): reverting the deletion → guard exit 0 (SC-001)
- A3 (US1): PR that only adds/strengthens tests → guard exit 0 (SC-003)
- A4 (US2): mutant total drops base→head → exit 0 SIMPLIFICATION (SC-004)
- A5 (US2): total unchanged but killed shrinks → exit 1 (FR-003)
- A6 (US3): zero-mutant both refs → exit 0 (SC-003)
- A7 (US3): killed>0 → 0 killed → exit 1 names file (FR-002)
- A8 (US3): missing head report for touched scoped file → exit 2 fail closed (FR-007)

## Unit (inner)
- U1: report parser reads killed/total/undetected per classname
- U2: relevance gate — scoped file absent from both reports is skipped
- U3: scope intersection (union of manifest <file> entries)
- U4: simplification rule head.total < base.total
- U5: determinism (same inputs → same verdict)
