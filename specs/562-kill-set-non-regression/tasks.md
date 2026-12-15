# Tasks: Kill-Set Non-Regression Guard

**Input**: Design documents from `/specs/562-kill-set-non-regression/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/

**Tests**: Included — this feature is delivered test-first (TDD gate).

**Organization**: Tasks grouped by user story; each behavior has a failing test before its implementation.

> **Reconciled 2026-12-15 (issue #1119):** the guard script and its 14-test suite are
> shipped and green (`dart test test/release/kill_set_non_regression_guard_test.dart`,
> `dart analyze` clean, `bash -n` clean). T005/T006 stay OPEN: changed-file detection
> (`git diff --name-only base...head` intersected with the scope manifests) is not
> implemented — the guard grades every scoped manifest file and skips files absent
> from both reports (the U2 test pins that as explicitly not a git-diff). T018/T019
> stay OPEN: no CI job invokes the guard yet, and no workflow produces the base/head
> mutation xunit reports it grades.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: parallelizable (different files, no incomplete deps)
- **[Story]**: US1/US2/US3
- Exact file paths included.

## Path Conventions

- Guard script: `scripts/check_kill_set_non_regression.sh`
- Guard test: `zorphy/test/release/kill_set_non_regression_guard_test.dart`
- CI: `.github/workflows/ci.yaml`

---

## Phase 1: Setup (Shared Infrastructure)

- [x] T001 Create the guard script skeleton `scripts/check_kill_set_non_regression.sh` with arg parsing (`--base`, `--head`, `--base-report`, `--head-report`, repeatable `--scope`) and exit codes 0/1/2 per `contracts/guard-cli.md`
- [x] T002 [P] Create the test harness scaffold `zorphy/test/release/kill_set_non_regression_guard_test.dart` with a temp-git-repo + synthetic-xunit helper (model on `lib_src_tree_diff_guard_test.dart`)

---

## Phase 2: Foundational (Blocking Prerequisites)

**⚠️ No user story work begins until this phase is complete.**

- [x] T003 [US1] Write a failing test in `zorphy/test/release/kill_set_non_regression_guard_test.dart` for the per-file report parser (killed = `<failure>`, undetected = `<failure type="undetected">`, total, kill-set assertion count)
- [x] T004 [US1] Implement the per-file report parser in `scripts/check_kill_set_non_regression.sh` to satisfy T003
- [ ] T005 [US1] [OPEN 2026-12-15] Write a failing test for changed-file detection (`git diff --name-only base...head`) intersected with the scope manifests
- [ ] T006 [US1] [OPEN 2026-12-15] Implement changed-file detection + scope intersection in `scripts/check_kill_set_non_regression.sh` to satisfy T005

**Checkpoint**: Report parsing + change detection ready.

---

## Phase 3: User Story 1 - A PR that weakens coverage is blocked (Priority: P1) 🎯 MVP

**Goal**: Fail the gate and name the file when a touched scoped file's killed count or kill-set assertions drop.

- [x] T007 [US1] Write a failing test: deleting kill-set assertions for a scoped file → guard exits 1 and names the file with before/after counts (SC-001, SC-002)
- [x] T008 [US1] Implement the regression verdict + named failure message in `scripts/check_kill_set_non_regression.sh` to satisfy T007
- [x] T009 [US1] Write a failing test: reverting the deletion → guard exits 0 (SC-001)
- [x] T010 [P] [US1] Write a failing test: a PR that only adds/strengthens tests → guard exits 0 (SC-003)
- [x] T011 [US1] Ensure T009 and T010 pass with the implementation from T008 (no extra logic)

**Checkpoint**: US1 independently deliverable — silent coverage reduction is blocked.

---

## Phase 4: User Story 2 - Equivalent-mutant simplification still passes (Priority: P2)

**Goal**: A proportional mutant-total drop is reported as SIMPLIFICATION, not a regression.

- [x] T012 [US2] Write a failing test: a touched scoped file whose mutant total drops base→head → guard exits 0 with a SIMPLIFICATION note (SC-004)
- [x] T013 [US2] Implement the SIMPLIFICATION verdict (head.total < base.total) in `scripts/check_kill_set_non_regression.sh` to satisfy T012
- [x] T014 [US2] Write a failing test: mutant total unchanged but kill set shrinks → guard exits 1 (no simplification credit) (FR-003)

**Checkpoint**: US2 — equivalent-mutant workflow preserved without an allowlist.

---

## Phase 5: User Story 3 - Zero-mutant and accounting files (Priority: P3)

**Goal**: No false positives on zero-mutant files; still catch a drop to zero killed.

- [x] T015 [US3] Write a failing test: a scoped file with zero mutants on both refs → guard exits 0 (SC-003)
- [x] T016 [US3] Write a failing test: a scoped file that drops from killed>0 to 0 killed → guard exits 1 naming the file (FR-002)
- [x] T017 [US3] Implement zero-mutant handling + missing-coverage fail-closed (exit 2) in `scripts/check_kill_set_non_regression.sh` to satisfy T015/T016 and FR-007

**Checkpoint**: US3 — zero-mutant and fail-closed behavior correct.

---

## Phase 6: Polish & Cross-Cutting

- [ ] T018 [OPEN 2026-12-15] Add a `kill_set_non_regression` job to `.github/workflows/ci.yaml` that runs the guard over the PR base/head reports and blocks merge on non-zero (FR-001, SC-001)
- [ ] T019 [P] [OPEN 2026-12-15] Document the guard in `scripts/local_ci.sh` so local runs match CI
- [x] T020 Run `dart test test/release/kill_set_non_regression_guard_test.dart` + `dart analyze --fatal-infos` + `bash -n scripts/check_kill_set_non_regression.sh` and record results

---

## Dependencies

- Setup (T001–T002) → Foundational (T003–T006) → US1 (T007–T011).
- US2 (T012–T014) and US3 (T015–T017) depend on Foundational; independent of each other.
- Polish (T018–T020) after all stories.

## Parallel Opportunities

- T002 parallel with T001.
- T010 parallel within US1.
- T019 parallel within Polish.

## MVP Scope

- US1 only (T001–T011): a silent kill-set reduction is blocked and named.

## Assumptions

- Per-file mutation xunit reports for base and head are produced by the existing sweep.
- Scoped files are defined by the existing mutation scope manifests.
