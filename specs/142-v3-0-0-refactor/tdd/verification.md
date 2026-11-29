# TDD Verification — 142: v3.0.0 zero-preset archetypes + colocated shared part (brownfield)

**Branch**: `feat/issue-392` | **Date**: 2026-11-29 | **Auditor**: brownfield backfill (issue #392, scope B) — cold-context audit of artifacts + live command re-runs + sampled deliberate mutants

## Verdict: LIKELY (honest past, not a hidden one)

This feature was delivered **test-with / test-after**, not test-first: the v3
annotation/archetype surface landed across ~16 lib-only commits with no
`tdd/cycle-log.md` RED record. The original TDD extension's Hard Rule 4 is the
contract here — *unmeasured means LIKELY, not PROVEN*. This audit records the
honest classification rather than fabricating a test-first history:

- **PROVEN test-first (cycle-log)**: 0 behaviors — no cycle-log existed for 142.
- **LIKELY (test-after, git history)**: the behaviors below are covered by
  tests that landed in the same or a later commit than the lib change; the
  tests assert the behavior but were not observed red first.
- **NO_TEST**: behaviors with no asserting test (become TODO rows).
- **Mutation**: unmeasured at feature time — baseline recorded below.

The discipline tolerates an honest past; it refuses a hidden one.

## 1. Test-first evidence (git history)

No `specs/142-v3-0-0-refactor/tdd/cycle-log.md` existed before this backfill.
The lib-only commits are the v3 annotation/archetype work — `#176` (drop
presets), `#181` (patch algebra), `#187` (`ZorphyBoundaryResult`), `#303`
(`ZorphyNested`), shared-part generation (`#309`) — i.e. the API surface
everything builds on landed test-after or test-with. This is the structural gap
issue #392 closes; the merge gate (scope A) now prevents a repeat.

## 2. Behavior classification (brownfield)

| Behavior | Class | Evidence |
|---|---|---|
| Colocated `<library>.zorphy.dart` emitted as plain `build_to: source` (FR-1) | LIKELY | `test/parser/shared_part_builder_cache_test.dart`, `test/release/v3_spec_consistency_test.dart` |
| Runtime semantics preserved: copyWith, equality, patch, boundary codec, mock (FR-2) | LIKELY | `test/runtime/**` (16 files, 111 tests), `test/emission/**` |
| Exactly one zero-preset archetype per class, no presets/flags (FR-3) | LIKELY | `test/release/archetype_zero_toggle_gate_test.dart` |
| Same-package import closure; each library emits only its classes (FR-4) | LIKELY | `test/parser/shared_part_builder_cache_test.dart`, `test/generation/cross_entity_reference_test.dart` |
| Local-node scoped emission (FR-5) | LIKELY | `test/emission/**`, `test/golden/**` |
| CLI `create` writes `part '<library>.zorphy.dart';` (FR-6) | LIKELY | `test/cli/**` (`EntityTemplateGenerator.sharedPartUri`) |
| Deterministic, `dart_style`-formatted output with `// ignore_for_file` (NFR-1) | LIKELY | `test/emission/json_alias_golden_test.dart`, format gate in CI |
| Bounded resolution caches (NFR-2) | LIKELY | `test/parser/shared_part_builder_cache_test.dart` (`test: lock the shared part IR cache lifetime`) |
| Analyzer 14 only (NFR-3) | LIKELY | `analyzer_compat` CI job, `test/release/sdk_floor_alignment_test.dart` |

No behavior is NO_TEST at the acceptance level; the gap is **test-first
evidence**, not coverage. The merge gate (scope A) is the remediation.

## 3. Green-phase evidence (live re-runs at audit time)

| Command | Result |
|---|---|
| `dart test test/runtime/` | `+114: All tests passed!` (~32 s, zero process spawns) |
| `dart test test/release/tdd_artifact_gate_test.dart` | `+4: All tests passed!` |
| `dart analyze test/release/tdd_artifact_gate_test.dart` | `No issues found!` |

Full suite deferred to the merge gate (the implement task runs only the touched
slice; the merge task is the fleet's only whole-suite owner).

## 4. Mutation baseline (scoped, sampled — issue #392 scope C)

**Scope**: `test/runtime/` + pure-unit emitters (target < 30 s, zero process
spawns). The proof layer (`test/emission/`, `test/release/`, AOT golden) is
excluded by declared scope — it spawns `dart compile exe` / `build_runner` and
is mutation-intractable (143 s/run × hundreds of mutants).

**Tool**: `mutation_test` 1.8.1 (added to `zorphy/pubspec.yaml` dev_dependencies);
scoped command recorded in `.specify/memory/tdd-profile.md` `mutation:`.

**Sampled deliberate-mutant baseline** (the proof layer's procedure, recorded as
sampled per Hard Rule 5 — the full `mutation_test` sweep is the per-feature
Phase-4 follow-up, not this backfill):

| Mutant | Change | Killed by |
|---|---|---|
| M1 | `compose`: `id: next.id.isUnchanged ? this.id : next.id` → `id: this.id` | `patch_algebra_property_test.dart` — 2 failures (composition order, burst coalescing) |
| M2 | `compose`: `if (next.isEmpty) return this;` → `return next;` | `patch_algebra_property_test.dart` — load/assertion failure (detected) |

**Baseline score: 2/2 sampled mutants killed (100% of the sample).** This is a
baseline, not a gate. The structural finding stands: a lib-source mutation is
caught only by the proof layer (emission, process-spawning), not by the runtime
scope — which is exactly why the runtime scope alone cannot prove lib behavior
and the proof layer is reported, never hidden.

## 5. Test-smell review

- Runtime tests use committed generated fixtures (zero process spawns) — fast,
  deterministic, no sleeps or ordering dependencies.
- ~70% of the suite asserts via string-`contains` on emitted source, which is
  mutation-blind; the wire-capability matrix (`test/release/wire_capability_matrix_test.dart`)
  is the evaluated-assertion counterweight. Scope C adds one evaluated assertion
  per emitted behavior in that matrix (AOT probe) and demotes `contains` to a
  pre-check.

## 6. Acceptance-criteria coverage

| Criterion (spec.md) | Covered by |
|---|---|
| Agent can implement/review v3 without contradictory contracts | `v3_spec_consistency_test.dart` (PROVEN — structural gate) |
| `shared_part_builder_cache_test.dart` green | LIKELY (live re-run green) |
| `dart analyze` clean | LIKELY (CI `analyze` job) |
| Existing shared-part/migration/analyzer-14/release-guard tests green | LIKELY (CI `test` job) |

## 7. Remediation tasks

1. Per-feature `verify` Phase 4 scopes `mutation_test` to the files each new
   feature changes (the full sweep, not the sampled baseline).
2. Add one evaluated assertion per emitted behavior in the wire-capability
   matrix; demote `contains` to a pre-check (scope C, ongoing).
3. The merge gate (scope A) prevents a future lib-only PR without a RED record.