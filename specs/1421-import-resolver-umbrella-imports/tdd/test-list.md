feature: 1421-import-resolver-umbrella-imports
branch: fix/issue-1421
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 3
planned_at: 1421
updated_at: 1421
suite_baseline: green
---
# Test List — 1421: ImportResolver emitted a spurious relative import for umbrella-provided $-prefixed field types

Backfilled from `tdd/cycle-log.md` (issue #1421, remediation for failed pool task
87740b5a; branch `fix/issue-1421`). `ImportResolver` treated ANY `$`-prefixed
field type as a local zorro sibling and emitted a relative import with no check
that the sibling exists or that the type is umbrella-provided — emitting the
broken `import '../zfa_money/zfa_money.dart'` into regenerated hosts. Fixed in
`zorphy/lib/src/cli/services/import_resolver.dart` (and the subtype path's dead
`r'\$'` guard). Test-first: strict paired test written before the fix.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | umbrella-provided `$ZfaMoney` (no local sibling) emits the umbrella import, not a relative one | SC-001 | cli | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| A2 | a genuine local sibling still emits a relative import | SC-002 | cli | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| A3 | no overreach: non-`$` and genuinely-local types route unchanged; subtype path fixed too | SC-003 | cli | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |