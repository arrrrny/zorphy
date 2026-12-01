# TDD Test List — 460: recursive @ZorphyUnion variant fields emit non-compiling changeTo* morphing methods

Feature: lower the abstract root/variant spelling (`$$Root` / `$Variant`) to the
concrete generated type in `changeTo*` morphing parameters, so a recursive
(self-referential) union variant field emits compiling morphing methods. The
emitter (`polymorphic_morphing_emitter.dart`) now applies the same `$`-stripping
`_lowerType` the class emitter uses on every other surface.
Companion to `specs/460-recursive-union-morphing/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A recursive union (`$$ShadNode` root; `CardNode`/`SelectNode`/`SelectOptionNode` variants) emits `changeTo*` parameters with the concrete type (`List<ShadNode>`, `ShadNode?`), not the abstract `$$`/`$` spelling | `zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart` | DONE |
| 2 | Every composed fixture (including the recursive union) analyzes clean — zero `argument_type_not_assignable` diagnostics | `zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart` | DONE |
| 3 | Sibling-variant field typed as `$Variant` lowers to the concrete variant type | `zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart` | DONE |
| 4 | No-regression: the existing #231 union matcher / morphing / generic hierarchy behaviors stay green | `zorphy/test/generation/issue_231_v3_matchers_morphing_test.dart` | DONE |

## Notes

- The RED is the generated-source analysis: the new test composes the recursive
  fixture through the real pipeline and asserts the analyzer reports no
  diagnostics; against the unfixed emitter it reports the 6
  `argument_type_not_assignable` errors.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.