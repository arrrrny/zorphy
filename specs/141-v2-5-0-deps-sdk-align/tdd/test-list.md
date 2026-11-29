---
feature: 141-v2-5-0-deps-sdk-align
branch: feat/issue-392
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 6
planned_at: 5870a52
updated_at: 5870a52
suite_baseline: green
---
# Test List — 141: v2.5.0 deps + SDK align (brownfield)

Backfilled brownfield (issue #392, scope B). v2.5.0 dependency/SDK alignment;
behaviors credited `DONE`/`BASELINE`/`TODO` against real tests/gates.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `dart pub get --no-example` produces zero `pubspec.lock` changes | SC-001 | characterization | BASELINE | committed lock + `dart pub get --enforce-lockfile` (CI) |
| A2 | zorphy + zorphy_migrator declare SDK floor `>=3.11.0`, no dep requires higher | SC-002 | example | DONE | `test/release/sdk_floor_alignment_test.dart` |
| A3 | Analyze-clean gate exists, passes, runs in the fast tier | SC-003 | example | DONE | `test/analysis/**` + CI `analyze` |
| A4 | Generated output byte-identical to 2.4.6 for standard fixtures | SC-004 | approval | BASELINE | `test/golden/**` |
| A5 | `dart test` (concurrency 2) green, `./scripts/local_ci.sh` exits 0 | SC-005 | example | BASELINE | CI `test` job |
| A6 | `check_version_sync.sh` passes; zorphy, zorphy_annotation, and zorphy_migrator versions are equal | SC-006 | example | DONE | `test/release/version_sync_test.dart` (version-equality across the 3 packages) |

## Out of scope

- 3.0.0 breaking changes: deferred (see spec 142).

## Verification commands

- Single test: `dart test -n "<name>" <file>`
- Full suite: `dart test`
- Mutation (scoped): see `.specify/memory/tdd-profile.md`