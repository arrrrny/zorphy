# TDD Test List — 972: a union variant's computed getter is a getter, not a wire field

Feature: a union variant's body-carrying getter is a **computed member**, not
payload. The parser classified it as a wire field, so it appeared in the emitted
codec and the wire refused no key for it — a value the author never declared as
payload became part of the wire contract.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A getter that carries a body is emitted as a getter on the generated variant, not as a payload field | `zorphy/test/emission/issue_972_computed_getter_test.dart` (`the leaf emits the getter instead of a stored field`) | DONE |
| 2 | The computed member contributes no key to the generated wire codec | `zorphy/test/emission/issue_972_computed_getter_test.dart` (`the computed getter is not a wire key`) | DONE |
| 3 | The generated surface analyzes clean, and the wire refuses the computed key at runtime | `zorphy/test/emission/issue_972_computed_getter_test.dart` (`the generated surface analyzes clean and the wire refuses the key`) | DONE |

| 4 | A getter that introduces a name no supertype declares stays a payload member — the nine `test/runtime/` field-list assertions still hold | `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` (`getters and fields are collected in declaration order, statics skipped` and 8 neighbours) | DONE |

| 5 | A body-less redeclaration of an inherited getter stays payload — it is stored and carried on the wire, because it promises the value instead of supplying one | `zorphy/test/emission/issue_972_computed_getter_test.dart` (`an abstract redeclaration of an inherited getter stays payload`) | DONE |

## Not in this PR (named, not silently dropped)

- **A getter with no body on the root.** The issue's reproduction is a variant
  overriding its root's getter with a body; an abstract getter with no body stays
  a declared field, which is what a root's payload contract is. Widening that
  classification is a separate change, with its own RED record.
