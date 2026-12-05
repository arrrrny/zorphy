# TDD Cycle Log — 585 (PR #602): report `ZORPHY_E001` for an archetype declared without the `$` prefix

Scope: the archetype-declaration guard added in `zorphy/lib/**` for issue #599.
A class annotated with `@ZorphyEntity` / `@ZorphyValue` / `@ZorphyState` /
`@ZorphyIntent` (and `@ZorphyUnion`, which lowers to a value) but declared
WITHOUT the `$` prefix collides with the class zorphy emits from it, surfacing
as a raw analyzer `duplicate_definition` cascade (20+ errors) that never names
the real cause. The `$`-prefixed name is the declaration vehicle
(`abstract class $Product` -> emitted `final class Product`), so the missing
prefix is now reported as a single `ZORPHY_E001` diagnostic before emission.

- `zorphy/lib/src/parser/hierarchy_resolver.dart` — `_resolveSubtree` emits
  `ZORPHY_E001` for any archetype class whose name lacks the `$` prefix; the
  message carries the `--> fix: declare the archetype as \`abstract class $<Name>\``
  line.
- `zorphy/lib/src/parser/polymorphic_ir.dart` — `ZorphyDiagnostic` gains optional
  `line`/`column`; `render()` appends ` (line:column)` only when present, so
  existing diagnostic strings are unchanged.
- `zorphy/lib/src/cli/services/project_validator.dart` — the L0-003 programmatic
  validator (behind `zorphy validate` / MCP `validate`) reports
  `[ZORPHY_E001] Invalid archetype declaration ... at <file>:<line>:<col>` with
  the `--> fix:` line; unparseable source fail-opens like the existing checks
  (issue #383).

## Cycle — ZORPHY_E001 for a non-`$` archetype declaration (issue #599)

**RED evidence (commands run from `zorphy/`):**

With the three lib files reverted to the merge-base source and the new tests in
place, the suite fails because no `ZORPHY_E001` is produced for a non-`$` name:

`dart test -j 2 test/parser/polymorphic_ir_test.dart test/validate_test.dart`
→ `00:15 +22 -4: Some tests failed.` — the parser test
`an archetype declared without the $ prefix names $Name` throws
`Bad state: No element` (the expected diagnostic is never emitted), and
`every archetype decorator without the $ prefix is reported` sees an empty set
instead of `Set:['PlainValue', 'PlainState', 'PlainIntent']`; the validator
tests `ProjectValidator reports ZORPHY_E001 for a union/archetype without the $
prefix` fail the same way.

**GREEN:** with the committed source the same command passes
(`00:15 +26: All tests passed!`). The guard emits a single `ZORPHY_E001` with
the `--> fix:` line for every archetype decorator, and the validator surfaces it
with `at <file>:<line>:<col>`.