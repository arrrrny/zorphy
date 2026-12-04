# TDD Test List — Issue #599 (spec 585, PR #602)

Bug: an archetype class annotated with `@ZorphyEntity` / `@ZorphyValue` /
`@ZorphyState` / `@ZorphyIntent` (and `@ZorphyUnion`, which lowers to a value)
but declared WITHOUT the `$` prefix collides with the class zorphy emits from
it, surfacing as a raw analyzer `duplicate_definition` cascade (20+ errors)
that never names the real cause.

## Behavior to pin (acceptance criteria)

1. An archetype class whose name lacks the `$` prefix is reported as a single
   `ZORPHY_E001` diagnostic before emission, naming `$<Name>` as the fix.
2. The guard covers every archetype decorator (`@ZorphyEntity`,
   `@ZorphyValue`, `@ZorphyState`, `@ZorphyIntent`, `@ZorphyUnion`).
3. `ZorphyDiagnostic` carries optional `line`/`column`; `render()` appends
   ` (line:column)` only when present, leaving existing diagnostic strings
   unchanged.
4. The L0-003 programmatic validator (`zorphy validate` / MCP `validate`)
   reports `[ZORPHY_E001] Invalid archetype declaration ... at <file>:<line>:<col>`
   with the `--> fix:` line, and fail-opens on unparseable source (issue #383).

## Tests

| Test | File | Status before fix |
|------|------|-------------------|
| ZORPHY_E001: an archetype declared without the $ prefix names $Name | `zorphy/test/parser/polymorphic_ir_test.dart` | RED (`Bad state: No element`) |
| ZORPHY_E001: every archetype decorator without the $ prefix is reported | `zorphy/test/parser/polymorphic_ir_test.dart` | RED (empty set instead of `Set:['PlainValue', 'PlainState', 'PlainIntent']`) |
| reports ZORPHY_E001 for a union without the $ prefix | `zorphy/test/validate_test.dart` | RED (no E001 emitted) |
| ZorphyDiagnostic.render appends `(line:column)` only when present | `zorphy/test/runtime/polymorphic_ir_evaluated_test.dart` | RED (render omitted coordinates) |