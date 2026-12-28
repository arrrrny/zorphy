feature: 1415-bound-describe
branch: fix/issue-1415
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 1415
updated_at: 1415
suite_baseline: green
---
# Test List — 1415: dead `_boundaryDescribe` helper in regenerated leafless parts

Backfilled from `tdd/cycle-log.md` (issue #1415; unblocks PR #1391 merge). The
analyze gate went red once PR #1391 removed the example's `.zorphy.dart`
exclusion: a leafless abstract root/intermediate part got an emitted but
unreferenced `_boundaryDescribe` helper (`unused_element`). Root cause fixed in
`BoundaryCodecEmitter.usedHelperSpecs` (`zorphy/lib/src/emission/boundary_codec_emitter.dart`).

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | a leafless dispatch root gets no dead `_boundaryDescribe` helper | SC-001 | emission | DONE | `zorphy/test/golden/boundary_codec_golden_test.dart` (leafless dispatch root) |
| A2 | regenerated leafless parts analyze clean under `--fatal-infos` | SC-002 | example | DONE | example `analyze` job |