---
feature: 1421-import-resolver-umbrella-imports
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1421: ImportResolver emitted a spurious relative import for umbrella-provided `$`-prefixed field types

Backfilled (issue #392, scope B). The cycle evidence, root cause and RED/GREEN
commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a `$`-prefixed field type with no local sibling directory resolves to the `zuraffa_core` umbrella import and never a broken relative import | #1421 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| R2 | a genuine local `$`-prefixed sibling keeps its relative import, and a non-`$` unknown type does not overreach into the umbrella | #1421 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `resolveSubtypeImports` routes an umbrella-provided `$` subtype field to the umbrella instead of the enum fallback | #1421 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| N2 | a local forward reference `$Customer` with no sibling directory keeps the relative import | #1422 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
