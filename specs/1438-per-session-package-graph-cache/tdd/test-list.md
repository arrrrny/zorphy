---
feature: 1438-per-session-package-graph-cache
loop: outside-in
spec_criteria: 1
suite_baseline: green
---
# Test List — 1438: per-analysis-session `_packageGraphCache`

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | the package-graph cache is keyed per analysis session (Expando) so a new session receives a fresh `_PkgGraph`, and `SharedPartCacheDebug.reset()` drops every session's retained graph | #1438 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | a new AnalysisSession never receives a stale `_PkgGraph` (sees a cross-library subtype file added between sessions) | #1438 | unit | DONE | `zorphy/test/shared_part_builder/builder_core_test.dart` |
