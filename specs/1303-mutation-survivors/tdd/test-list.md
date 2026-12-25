---
feature: 1303-mutation-survivors
branch: chore/issue-1303
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 1
planned_at: 51387145746
updated_at: 51387145746
suite_baseline: green
---
# Test List — 1303: the mutation survivors

Backfilled brownfield (issue #392, scope B). A mutation run
(https://github.com/arrrrny/zorphy/actions/runs/51387145746, job
158980314746) left undetected survivors across 30 `zorphy` source files. This
log records every mutant this change killed (RED = the mutation applied to the
source made the paired test fail; GREEN = the source restored and the test
green) and every survivor that is equivalent on valid input or needs a fixture
the emitter cannot produce validly. No whole-repo sweep was run — the fast
paired classification + hand-applied per-mutant pairs are the evidence.

Test-only changes: every fix below adds an assertion to an existing paired test.
No source behaviour was reshaped (the sources were already correct); the mutants
were killed by missing coverage. `dart analyze` and `dart format` are clean on
the touched files.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| M1 | `inspect_commands.dart` / `update_commands.dart` — 10 mutants (L36/L123/L169/L225 dir+`--source`, L55/L60/L83/L84 update logic) killed | #1303 | example | DONE | paired CLI/command tests (commit f474a21c) |
| M2 | `checks_indexes.dart` L153, `checks_indexes_helpers.dart` L104 killed | #1303 | example | DONE | paired index tests (commit 30d496d1) |
| M3 | `class_fragments.dart` L94 or/eq/if, L95 eq killed | #1303 | example | DONE | paired class-fragment tests (commit a45acca5) |
| M4 | `intent_emitter.dart` no-intents regression test added (L140 `&&`->`||` gap documented) | #1303 | example | DONE | `intent_emitter` no-intents regression test (commit 8f8b3894) |
| M5 | `class_field_helpers.dart` L23 (both regex splits), L26, L33 (both \|\|/and and ==/!=), L54/L55/L56 (\&\&->\|\| on List/Set/Map) killed | #1303 | example | DONE | paired field-helper tests (commit f1457170) |
| M6 | `towire_body.dart` L34, L25 (both), L49, L51 (both), L156 killed | #1303 | example | DONE | paired toWire-body tests (commit 199d4dd7) |
| M7 | `encode_typeparams.dart` L39/L70/L90/L93/L94/L96/L100/L101/L102/L106/L114 killed | #1303 | example | DONE | paired type-param tests (commit 2f65f110) |
| M8 | `collection_seeds.dart` L137 killed | #1303 | example | DONE | paired collection-seed test (commit 8dc7d0fa) |

## Equivalent on valid input (documented, per #1308 L318 precedent)

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| E1 | `checks_indexes_helpers.dart` L34 and/geq — guards hold on every valid input; no test distinguishes without an invalid-input fixture | #1303 | characterization | BASELINE | — (equivalent) |
| E2 | `class_field_helpers.dart` L23 `!(super)` — added regex alternative only equivalent on valid input | #1303 | characterization | BASELINE | — (equivalent) |
| E3 | `node_reader_types.dart` L171 `\|\|`/`&&` type-arguments guard agree | #1303 | characterization | BASELINE | — (equivalent) |

## Needs a fixture the emitter cannot produce / broader harness (not killed)

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `intent_emitter.dart` L140 `&&`->`\|\|` — needs a concrete non-intent archetype | #1303 | example | TODO | — (gap) |
| N2 | `encode_typeparams.dart` L143 (`_known` root walk) — needs a full-hierarchy `emitCodec` fixture | #1303 | example | TODO | — (gap) |
| N3 | `class_fragments.dart` L86 (sentinel `&&`->`\|\|`) — needs a 2-root hierarchy | #1303 | example | TODO | — (gap) |
| N4 | `variant_scanner.dart` L62/L66 (`_splitArgs` bracket/comma) — need a fixture | #1303 | example | TODO | — (gap) |

## Verification commands

- Paired slices: run the named paired test files listed above.
- Mutation classification evidence: `tdd/cycle-log.md` in this directory.