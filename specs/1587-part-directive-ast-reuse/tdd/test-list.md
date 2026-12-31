---
feature: 1587-part-directive-ast-reuse
branch: feat/issue-1587
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 9312dabf
updated_at: 467a8f9
suite_baseline: green
---
# Test List — 1587: `_validatePartDirective` reuses the resolved AST instead of re-reading the input library

The RED cycle lives in `tdd/cycle-log.md` (issue #1587): the old
`_validatePartDirective` re-read the input library from disk once the AST was
already resolved; the fix hoists the `CompilationUnit` and validates the
directive from the AST (0 reads), keeping the source-read + warning fallback
only for resolvers that cannot expose the AST. Backfilled from that log; every
row is credited `DONE` only against a test file that exists and passes on the
fix.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | The input library is not re-read via `readAsString` once the AST is available — the part directive is validated from the resolved `CompilationUnit` (0 reads) | DONE | `test/shared_part_builder/builder_core_build_test.dart` |
| 2 | A missing part directive with the AST available still throws `InvalidGenerationSourceError` before any write, without re-reading the input | DONE | `test/shared_part_builder/builder_core_build_test.dart` |

## Evidence

- `dart test -j 2 test/shared_part_builder/builder_core_build_test.dart` (on the fix) → 5 passed, `GREEN_EXIT=0`; on the old base code row 1 fails (`Expected: <0> Actual: <1>`, `RED_EXIT=1`).
- `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD` passes with this cycle-log + test list present (the PR-1652 review finding).