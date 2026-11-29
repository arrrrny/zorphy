---
feature: 001-v2-foundation-migrator
branch: feat/issue-392
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 9
planned_at: 5870a52
updated_at: 5870a52
suite_baseline: green
---
# Test List — 001: v2 foundation + migrator (brownfield)

Backfilled brownfield (issue #392, scope B). This is a v2-line feature; the
behaviors are credited `DONE` where a real asserting test exists, `BASELINE`
where the behavior is characterized by an existing gate, `TODO` where no test
exists. The v3 line (spec 142) supersedes the preset/`generate*` parts of this
spec; those rows are marked accordingly.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `dart pub get` resolves with analyzer 14, `dart analyze` clean | SC-001 | example | BASELINE | CI `analyze` job |
| A2 | CI matrix green for analyzer 13/14 | SC-002 | example | BASELINE | CI `analyzer_compat` (14 only on v3) |
| A3 | Exactly one builder in build.yaml; sealed fixture generates with `@zorphy` only | SC-003 | example | DONE | `test/generation/**` |
| A4 | `@Zorphy()` default output byte-identical to v1.9.0 golden | SC-004 | approval | BASELINE | `test/golden/**` |
| A5 | Zero `static` mutable maps in generator/builder | SC-005 | characterization | BASELINE | `test/release/generated_amplification_guard_test.dart` |
| A6 | Migrator golden fixtures convert byte-identical; `--dry-run`/`--fail-on-manual` | SC-006 | example | DONE | `zorphy_migrator/test/**` |
| A7 | ≥10-class freezed smoke fixture migrates end-to-end | SC-007 | example | DONE | `zorphy_migrator/test/**` |
| A8 | README/website comparison + migration guide merged | SC-008 | example | TODO | (docs; no test) |
| A9 | CHANGELOG entries in all 3 packages | SC-009 | example | TODO | (release checklist) |

## Out of scope

- Preset/`generate*` selection: superseded by v3 zero-preset archetypes (spec 142).
- Analyzer 13 leg: retired on the v3 line (spec 142 NFR-3).

## Verification commands

- Single test: `dart test -n "<name>" <file>`
- Full suite: `dart test`
- Mutation (scoped): see `.specify/memory/tdd-profile.md`