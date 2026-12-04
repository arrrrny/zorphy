# Bug Assessment: ZORPHY_E001 for archetypes declared without the `$` prefix

- **Slug**: archetype-dollar-prefix
- **Created**: 2026-12-04
- **Source**: https://github.com/arrrrny/zorphy/issues/599
- **Verdict**: valid
- **Severity**: medium

## Report (summarized)

An archetype class annotated with `@ZorphyEntity` (or `@ZorphyValue` /
`@ZorphyState` / `@ZorphyIntent`) but declared WITHOUT the `$` prefix fails
with a raw analyzer `duplicate_definition` cascade (20+ errors) that never
names the real cause. The correct declaration is `abstract class $Product`;
the generator emits `final class Product` from it.

## Symptom

`dart analyze` on a non-prefixed archetype reports
`The name 'Product' is already defined. - duplicate_definition` plus
cascading `type_argument_not_matching_bounds` errors. Expected: a single
zorphy diagnostic `ZORPHY_E001` naming the class, its file/line/column, and
the fix (`declare the archetype as `abstract class $Product``).

## Reproduction

1. Write a library with `@ZorphyEntity(principalKey: #id) abstract class Product { String get id; }` and `part 'product.zorphy.dart';`.
2. Run `dart analyze` (or `build_runner build`).
3. Observe the `duplicate_definition` cascade instead of a zorphy diagnostic.

## Suspected Code Paths

- `zorphy/lib/src/parser/archetype_parser.dart:157` — `ArchetypeParser.parse` detects the archetype annotation but never checks the `$` prefix of the class name.
- `zorphy/lib/src/parser/hierarchy_resolver.dart:603` — `_resolveSubtree` emits `ZORPHY_E001` for principalKey problems only; the missing-prefix case is absent.
- `zorphy/lib/src/cli/services/project_validator.dart:62` — `ProjectValidator.validate` (the L0-003 programmatic validator behind `zorphy validate` / MCP `validate`) checks part directives and generated files but not the `$` prefix.

## Root Cause Hypothesis

High confidence. The `$` prefix is the declaration vehicle convention (the
generator emits the unprefixed class from the `$`-prefixed declaration), but
no layer validates it before emission, so the collision surfaces as raw
analyzer errors.

## Proposed Remediation

**Preferred**: report `ZORPHY_E001` in both the resolver (pre-emission,
generation-blocking, with line/column when the analyzer supplies them) and
the `ProjectValidator` (file:line:column + `--> fix:` line), covering all
four archetype decorators.

**Files likely to change**:
- `zorphy/lib/src/parser/polymorphic_ir.dart` (diagnostic location fields)
- `zorphy/lib/src/parser/hierarchy_resolver.dart` (missing-prefix diagnostic)
- `zorphy/lib/src/cli/services/project_validator.dart` (validator check)
- `zorphy/test/parser/polymorphic_ir_test.dart`, `zorphy/test/validate_test.dart` (regression tests)

**Tests to add or update**:
- Parser: non-`$` `@ZorphyEntity` yields E001 with the `--> fix:` line; all four decorators covered.
- Validator: non-`$` archetype yields `[ZORPHY_E001] ... file:line:col` with the fix suggestion.

## Risks & Considerations

- Diagnostic string is a public contract (`render()`); new optional fields
  keep existing renders unchanged.
- No API breakage; no migration.

## Open Questions

- None.