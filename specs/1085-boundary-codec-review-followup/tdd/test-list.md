---
feature: 1085-boundary-codec-review-followup
branch: fix/1082-followup-review-findings
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 886037ba
updated_at: 25f24049
suite_baseline: green
---
# Test List — 1085: boundary codec review follow-up

The two Minor findings the review of `arrrrny/zorphy#1082` left unowned, plus the
paired-test and stale-comment chores the same review named. Backfilled from this
spec's own cycle log; every row is credited `DONE` only against a test file that
exists and passes on the commit that landed it.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | The caller's encoder is forwarded into `Set<T>` elements, so a set round-trips through the caller's codec instead of the withheld default | DONE | `test/emission/boundary_codec_emitter_test.dart` |
| 2 | The withheld-variant round trip is pinned: a variant the emitter withholds decodes through the caller's decoder rather than throwing | DONE | `test/emission/archetype_composer_test.dart` |
| 3 | The wire-capability matrix carries the set-encoder row, so the forwarding claim is executable rather than read off the emitter | DONE | `test/release/wire_capability_matrix_test.dart` |
| 4 | The composer's comments match the code again (the review's stale-comment finding); no behavior change, and the emission it documents stays pinned by row 2 | DONE | `test/emission/archetype_composer_test.dart` |

## Evidence

- `dart test test/emission/archetype_composer_test.dart test/emission/boundary_codec_emitter_test.dart test/release/wire_capability_matrix_test.dart` → 32 passed on the merged commit.
- `dart analyze lib` clean, `dart format --set-exit-if-changed lib test` clean.
