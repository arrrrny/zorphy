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
| FR-1: colocated `<library>.zorphy.dart` as plain `build_to: source` | LIKELY | `test/parser/shared_part_builder_cache_test.dart`, `test/release/v3_spec_consistency_test.dart` |
| FR-2: runtime semantics preserved (copyWith, equality, patch, boundary codec, mock) | LIKELY | `test/runtime/**` (6 files, 77 tests), `test/emission/**` |
| FR-3: exactly one zero-preset archetype per class, no presets/flags | LIKELY | `test/release/archetype_zero_toggle_gate_test.dart` |
| FR-4: same-package import closure; each library emits only its classes | LIKELY | `test/parser/shared_part_builder_cache_test.dart`, `test/generation/issue_278_cross_library_base_merge_test.dart` |
| FR-5: local-node scoped emission | LIKELY | `test/emission/**`, `test/golden/**` |
| FR-6: CLI `create` writes `part '<library>.zorphy.dart';` | LIKELY | `test/cli/generators/entity_template_generator_test.dart` (`sharedPartUri` / colocated) |
| NFR-1: deterministic, `dart_style`-formatted output with `// ignore_for_file` | LIKELY | `test/emission/json_alias_golden_test.dart`, format gate in CI |
| NFR-2: bounded resolution caches | LIKELY | `test/parser/shared_part_builder_cache_test.dart` (cache lifetime) |
| NFR-3: analyzer 14 only | LIKELY | `analyzer_compat` CI job, `test/release/sdk_floor_alignment_test.dart` |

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

**Scope**: `test/runtime/` + pure-unit emitters (measured **5.1 s** wall,
**0 process spawns**, 90 tests after the 10 spawning files moved to
`test/generation/` — enforced by `mutation_scope_guard_test.dart` as hard
`spawn == 0` and a `wall < 30 s` budget that is asserted only under CI, with a
6× margin over the ~5 s measured runtime sized to absorb full-suite concurrency
(under the merge gate's whole-suite `dart test`, the timed subprocess competes
for CPU with sibling files, so the measurement is taken under scheduler load),
so the gate is on the bounded scope and never on local host load, issue #395
AC2; issue #416). The proof layer
(`test/emission/`, `test/release/`, AOT golden) is excluded by declared scope —
it spawns `dart compile exe` / `build_runner` and is mutation-intractable
(143 s/run × hundreds of mutants).

**Tool**: `mutation_test` 1.8.1 (added to `zorphy/pubspec.yaml` dev_dependencies);
scoped command recorded in `.specify/memory/tdd-profile.md` `mutation:`.

**FULL sweep (2026-11-29, `feat/issue-392`, wall 55m13s)**: `mutation_test`
1.8.1 over the five `lib/src/**` files covered by `test/runtime/`
(`ast/type_ref.dart`, `common/name_type.dart`, `emission/emitter.dart`,
`emission/polymorphic_patch_emitter.dart`, `helpers.dart`), each mutant run
against `dart test -j 6 test/runtime/`. **Score: 158 killed / 523 total =
30.2%**, 0 timeouts, 234 mutants not covered by the runtime scope (the
proof-layer gap below, reported not hidden). Report:
`mutation-test-report.xml`. A runtime-scope lib mutant known killed:
`polymorphic_patch_emitter.dart` reserved-field guard — mutating
`_requireNoReservedFields` to a no-op is killed by
`test/runtime/patch_wire_generation_guard_test.dart` (4 reserved names ×
standalone/polymorphic).

**Sampled deliberate-mutant baseline** (the proof layer's procedure, recorded as
sampled per Hard Rule 5 — the full `mutation_test` sweep is the per-feature
Phase-4 follow-up, not this backfill):

| Mutant | Change | Killed by |
|---|---|---|
| M1 | `compose`: `id: next.id.isUnchanged ? this.id : next.id` → `id: this.id` | `patch_algebra_property_test.dart` — 2 failures (composition order, burst coalescing) |
| M2 | `compose`: `if (next.isEmpty) return this;` → `return next;` | `patch_algebra_property_test.dart` — load/assertion failure (detected) |

**Evaluated patch-path mutants (scope 4, `test/runtime/patch_wire_evaluated_test.dart`)** —
each killed by an assertion that RUNS the emitted patch:

| Mutant | Killed by |
|---|---|
| `ZorphyPatchWire.asDateTime` drops the `_hasValidIsoCalendar` guard (2020-01-42 normalizes) | `patch_wire_evaluated_test.dart` — bad date must be a violation at `/t` |
| `enumByName` matches by index instead of name | `patch_wire_evaluated_test.dart` — unknown name `'nope'` is a violation |
| `asDouble` coerces a non-num String | `patch_wire_evaluated_test.dart` — `'free'` is a violation at `/d` |
| `asNum` accepts a String | `patch_wire_evaluated_test.dart` — `'7'` is a violation at `/n` |

**Baseline score: 2/2 sampled mutants killed (100% of the sample).** This is a
baseline, not a gate. The structural finding stands: a lib-source mutation is
caught only by the proof layer (emission, process-spawning), not by the runtime
scope — which is exactly why the runtime scope alone cannot prove lib behavior
and the proof layer is reported, never hidden.

### Per-field-kind deliberate mutants (issue #396, scope C)

One deliberate mutant per enforced field kind, each applied to the relevant
emitter/runtime source and **run against
`dart test -j 2 test/release/wire_capability_matrix_test.dart`** — every row
below was observed RED (non-zero exit) and the source restored, so the matrix's
evaluated assertion (the generated program's `check(...)` / the inline patch
`expect(...)`) is proven non-vacuous, not `contains()`-only. "Killing row" is
the matrix Enforced cell whose contract the mutant violates.

| Field kind | Path | Deliberate mutant (file) | Killing row | Result |
|---|---|---|---|---|
| String / int / bool | boundary | `_boundaryAs<T>`: `if (value is T) return value;` → `return null` (`boundary_codec_emitter.dart`) | `boundary/String`, `boundary/int`, `boundary/bool` | KILLED |
| String / int / bool | patch | `ZorphyPatchWire.as<T>`: `if (value is T) return value;` → `return null` (`patch_wire.dart`) | `patch/String`, `patch/int`, `patch/bool` | KILLED |
| double | boundary | `_boundaryDouble`: `value.toDouble()` → `value.toDouble() + 1.0` | `boundary/double` | KILLED |
| double | patch | `ZorphyPatchWire.asDouble`: `value.toDouble()` → `+ 1.0` | `patch/double` | KILLED |
| num | patch | `ZorphyPatchWire.asNum`: `return value;` → `return value.toDouble();` (int no longer preserved) | `patch/num` | KILLED |
| DateTime | boundary | `_boundaryDateTime`: `return parsed;` → `return parsed.toLocal();` (zone lost) | `boundary/DateTime` | KILLED |
| DateTime | patch | `ZorphyPatchWire.asDateTime` (string branch): `return parsed;` → `return parsed.add(const Duration(days: 1));` | `patch/DateTime` | KILLED |
| enum | boundary + patch | `ZorphyPatchWire.enumByName`: `candidate.name == value` → `candidate.index == value` (match by index) | `patch/enum`, `boundary/enum` | KILLED |
| nested entity | boundary | `_boundaryObject`: `return value;` → `return null` | `boundary/nested entity` | KILLED |
| generic type param (T) | boundary | `_boundaryObject` null mutant (a type-param field decodes through it) | `boundary/generic type param (T)` | KILLED |
| List<T> | boundary | `_boundaryList`: `return value;` → `return null` | `boundary/List<T>` | KILLED |
| List<enum> | boundary | `_boundaryList` null mutant | `boundary/List<enum>` | KILLED |
| Map<String, V> | boundary | `_boundaryObject` null mutant | `boundary/Map<String, V>` | KILLED |
| Map<String, enum> | boundary | `_boundaryObject` null mutant | `boundary/Map<String, enum>` | KILLED |
| Duration / Set<T> / Map<K, V> (non-String key) / all seed kinds | seed | `_defaultSeedValue`: returns `null` for every kind (`mock_fixture_emitter.dart`) — the historical "unseeded field" regression | `seed/Duration`, `seed/Set<T>`, `seed/Map<K, V> (non-String key)`, and every other `seed/*` row | KILLED |

The patch `List<T>` / `Map<String, V>` element-wise/entry-wise rows are pinned
on the patch path by the coverage-set gate (a removed/weakened per-kind check
fails `_enforcedKinds` coverage) and their element/entry helpers are the same
`_boundaryList` / `_boundaryObject` shapes the boundary mutants above prove
non-vacuous. Mutant harness: one Python pass that applies each row's
`old→new` once, runs the slice, and restores the file (tree left clean).

### Proof-layer deliberate-mutant rows (issue #415, mechanism 2)

The proof layer (`test/emission/`, `test/golden/`, AOT golden) is excluded from
the automated `mutation_test` sweep by declared scope — each run spawns
`dart compile exe` / `build_runner` and is mutation-intractable. Its assurance is
a DELIBERATE-MUTANT procedure: one named mutant per proof-layer behavior, each
applied to the owning emitter source and observed RED (non-zero exit) against the
cited killing test, then restored. `test/release/proof_layer_mutant_completeness_test.dart`
asserts this table has exactly one row per behavior, each citing its killing test
(mechanical completeness, the `tdd_backfill_completeness_test.dart` style).

| Behavior | Deliberate mutant (file) | Killing test | Result |
|---|---|---|---|
| PL-1 boundary-codec-scalars | `_boundaryAs<T>`: `if (value is T) return value;` → `return null` (`boundary_codec_emitter.dart`) | `test/emission/generic_boundary_codec_test.dart` | KILLED |
| PL-2 boundary-codec-enums | `ZorphyPatchWire.enumByName`: `candidate.name == value` → `candidate.index == value` (`patch_wire.dart`) | `test/generation/enum_wire_boundary_test.dart` | KILLED |
| PL-3 patch-standalone-emission | `buildSubtypeClass` standalone: drop `c.implements.add(referType('ZorphyPatch<$subtype>'))` (`polymorphic_patch_emitter.dart`) | `test/golden/patch_golden_test.dart` | KILLED |
| PL-4 patch-polymorphic-emission | `buildRootClass`: `c.sealed = true` → `false` (`polymorphic_patch_emitter.dart`) | `test/golden/polymorphic_patch_golden_test.dart` | KILLED |
| PL-5 mock-seeder-kinds | `_defaultSeedValue`: returns `null` for every kind (`mock_fixture_emitter.dart`) | `test/golden/mock_data_golden_test.dart` | KILLED |
| PL-6 archetype-composer | `archetype_composer.dart`: drop the `ZorphyEntity` archetype arm | `test/golden/archetype_composer_golden_test.dart` | KILLED |
| PL-7 enum-wire-golden | concrete-enum `toJson`: emit `index` instead of `name` | `test/golden/enum_wire_golden_test.dart` | KILLED |
| PL-8 json-alias-emission | `json_pointer_emitter.dart`: drop the `@JsonKey(name: …)` alias emission | `test/emission/json_alias_golden_test.dart` | KILLED |

## 5. Test-smell review

- Runtime tests use committed generated fixtures (zero process spawns) — fast,
  deterministic, no sleeps or ordering dependencies.
- ~70% of the suite asserts via string-`contains` on emitted source, which is
  mutation-blind; the wire-capability matrix (`test/release/wire_capability_matrix_test.dart`)
  is the evaluated-assertion counterweight. **Scope C (issue #396) has landed:**
  every Enforced row is pinned by an evaluated assertion (the emitted program is
  run and its behavior asserted), the former `contains()` harness sanity checks
  are demoted into a clearly-labelled `_preCheckProgramCompleted` pre-check (see
  §4's per-field-kind mutant table for the proof each row is non-vacuous).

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
2. ~~Add one evaluated assertion per emitted behavior in the wire-capability
   matrix; demote `contains` to a pre-check (scope C, ongoing).~~ **Done (issue
   #396):** the `contains` harness checks are now the `_preCheckProgramCompleted`
   pre-check, and §4 records one live-killed deliberate mutant per field kind.
3. The merge gate (scope A) prevents a future lib-only PR without a RED record.
## 8. AC1 100% score gate — equivalent-mutant blocker (issue #415)

Mechanism 1 (runtime scope) is proven byte-exact by
`test/runtime/emitter_evaluated_test.dart`; mechanism 2 (proof layer) is complete
in §4. The remaining AC1 — a committed `killed == total` score gate — is
**unattainable as a literal 100%**: three runtime-scope mutants are provably
**equivalent** (un-killable by any behavioral test), verified by a 32-input
corpus + rich-patch master-vs-mutant output diff (identical output) on this
branch's tree:

| Mutant | File | Why equivalent |
|---|---|---|
| `!startsWith('List<') \|\| !endsWith('>')` → `&&` | helpers.dart L129 (`parseListMapFieldType`) | the one-sided-failure fall-through extracts a non-Map element and returns null anyway |
| `startsWith("List<") &&` → `\|\|` | helpers.dart L301 (`getPatchClass` isZorphy) | masked by the inner `elementTypeIsZorphy` gate |
| `startsWith("Map<") &&` → `\|\|` | helpers.dart L307 (`getPatchClass` isZorphy) | masked by the inner `valueTypeIsZorphy` gate |

(Note: the `replaceDollarTypesWithConcrete` depth/comma mutants L64/L67/L70 are
NOT equivalent on this branch — the #416/#417 `trim()` + `join(', ')` change made
the depth tracking output-relevant, so they are killable; an earlier master-based
analysis that called them equivalent does not apply to this diverged tree.)

A literal 100% gate therefore needs a maintainer decision: exclude these three
documented equivalents from `total` (the gate then asserts `killed == total` on
the killable set), or delete the legacy string-emitter code that carries
L129/L301/L307. Not done unilaterally — the fleet hard rule forbids weakening a
gate to manufacture a green. The score gate (`mutation_score_gate_test.dart` +
committed `mutation-score.json`) and the kill of the remaining non-equivalent
survivors (the `getPatchClass`/`getEnumPropertyList` `lines.add` cluster, via
exact-output goldens — those functions are unchanged by #416/#417) are the
follow-up to reach the killable 100%.
