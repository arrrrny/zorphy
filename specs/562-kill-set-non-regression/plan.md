# Implementation Plan: Kill-Set Non-Regression Guard

**Branch**: `562-kill-set-non-regression` | **Date**: 2026-12-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/562-kill-set-non-regression/spec.md`

## Summary

Add a deterministic merge-gate guard that fails a pull request when it reduces
mutation coverage for any scoped production file. The guard compares the base and
pull-request revisions' per-file mutation reports (killed / total / undetected) plus
the kill-set assertion counts, and fails with the offending file named and the
before/after numbers. The only non-regression path is a documented
behavior-preserving simplification that also lowers the file's mutant total. The
implementation follows the repo's existing guard pattern: a `scripts/*.sh` guard
backed by a Dart test in `zorphy/test/release/` that drives it against throwaway git
repos (mirrors `check_lib_src_tree.sh` / `mutation_gate.sh`).

## Technical Context

**Language/Version**: Dart 3.14 (tests) + Bash (guard script)

**Primary Dependencies**: `package:test` for the guard test; existing
`scripts/mutation_test_command.sh` + mutation xunit reports as the coverage source

**Storage**: N/A (reads committed xunit/HTML mutation reports + git diffs)

**Testing**: `dart test test/release/kill_set_non_regression_guard_test.dart` (temp-repo harness)

**Target Platform**: CI (GitHub Actions) + local `scripts/local_ci.sh`

**Project Type**: Monorepo tooling guard (Dart packages + bash CI scripts)

**Performance Goals**: Guard runs in < 2 s on the report set (no test execution)

**Constraints**: Deterministic only (no wall-clock); fail closed on missing/stale
reports; no allowlist/per-file exemption (FR-007, FR-008, FR-009)

**Scale/Scope**: One guard script + one Dart test + one CI job; covers all scoped
files in `zorphy/mutation-scope.xml` and `zorphy_migrator/mutation-scope.xml`

## Constitution Check

*GATE: `.specify/memory/constitution.md` is the unfilled template (placeholder
principles only) — no enforceable gates. The repo's authoritative rules live in
`AGENTS.md`; the design honors them: 100% code_builder for emission (N/A here),
deterministic CI assertions only (FR-008), no allowlists (FR-009), test-first (this
plan feeds `/speckit.tdd.plan`). PASS.*

## Project Structure

### Documentation (this feature)

```text
specs/562-kill-set-non-regression/
├── plan.md              # This file
├── research.md          # Phase 0
├── data-model.md        # Phase 1
├── quickstart.md        # Phase 1
├── contracts/           # Phase 1 (guard CLI contract)
└── tasks.md             # /speckit-tasks output
```

### Source Code (repository root)

```text
scripts/
└── check_kill_set_non_regression.sh   # the guard (base vs PR per-file coverage)

zorphy/test/release/
└── kill_set_non_regression_guard_test.dart  # temp-repo harness, red-green

.github/workflows/ci.yaml              # add the guard job to the merge gate
```

**Structure Decision**: Single guard script + Dart test, matching the existing
`check_lib_src_tree.sh` / `lib_src_tree_diff_guard_test.dart` pattern. The guard is
pure structure: it reads two xunit reports (base, PR) and a changed-files list, and
compares per-file killed/total and kill-set assertion counts.

## Complexity Tracking

> No constitution violations; no entries.
