---
feature: 1079-red-suite-codec-scope
branch: fix/golden-wire-capability
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: bdf39ef2
updated_at: dc642748
suite_baseline: red
---
# Test List — red-suite codec scope + probe fidelity

Two of the four causes behind master's red suite (`3002 passed, 20 failed,
1 skipped`), reproduced on `bdf39ef2` and again at the shipped `v3.8.2` tag so
no row below can be blamed on a merge. The working copy was
`~/releases/z-1079`; that label is a directory name, not zorphy issue #1079.

Every row is credited `DONE` only against a test file that exists and passes on
the commit that landed it. Nothing here is `TODO`: the four causes were fixed
before this list was written (clusters A and D by the operator, B and C here).

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| B1 | A generic union DISPATCH root emits a bounded codec (`static ZorphyBoundaryResult<Box<T>> fromWire<T>(...)`, forwarding its decoder positionally to the leaf) while its patch and mock surfaces stay fail-closed | DONE | `test/golden/archetype_composer_golden_test.dart` |
| B2 | The claim behind B1 is executable, not read off the emitter: the wire-capability matrix composes that shape, compiles it and runs it | DONE | `test/release/wire_capability_matrix_test.dart` |
| C1 | An emitted fragment is probed as a `part of` the author's library, so the plain interfaces it forwards resolve instead of reading as `implements_non_class` | DONE | `test/emission/issue_972_computed_getter_test.dart` |
| C2 | An inherited field is rebound into the receiving node's type-parameter scope, so `_boundaryAs<T>` inside `fromWire<U>` resolves | DONE | `test/generation/issue_231_v3_matchers_morphing_test.dart` |
| C3 | `toWire`'s encoder is named at the hierarchy root (Dart requires a named optional parameter to keep its name across an override) while the type keeps the local spelling | DONE | `test/generation/issue_231_v3_matchers_morphing_test.dart` |
| C4 | A leaf with a tighter bound than its dispatcher is instantiated at its own parameters; both dispatch arms apply the same `typeParameterSatisfies` predicate the matcher and morphing emitters gate on | DONE | `test/generation/issue_231_v3_matchers_morphing_test.dart` |
| C5 | The archetype e2e headers still name the wire capability, asserted with folded whitespace so a formatter re-wrap is not a failure | DONE | `test/generation/issue_223_v3_archetypes_e2e_test.dart` |
| A1 | The entity golden pins the folded `sealed class ... implements ZorphyEntityBase<String>, ZorphyBoundedWireEncodable` declaration | DONE | `test/golden/entity_and_value_golden_test.dart` |

## RED evidence

Each row was observed failing before it passed:

- `dart test test/golden/archetype_composer_golden_test.dart` → `00:05 +9 -1`
- `dart test test/emission/issue_972_computed_getter_test.dart` → 3 × `implements_non_class`
- `dart test test/generation/issue_231_v3_matchers_morphing_test.dart` → 5 diagnostics (`undefined_class 'T'`, an invalid named-parameter override, an instantiation at the dispatcher's bounds)
- `dart test test/generation/issue_223_v3_archetypes_e2e_test.dart` → 4 failures
- `dart test test/golden/entity_and_value_golden_test.dart` → the header substring, broken by the formatter's wrap

## GREEN evidence

- B and C: `dart test test/contracts test/proof test/dda test/core/builder/factories` → 865 passed; `dart test test/emission test/runtime` → 1764 passed, 0 failed.
- A: `dart test test/golden/entity_and_value_golden_test.dart` → 21 passed.
- Both commits: `dart analyze --fatal-infos` clean, `dart format --set-exit-if-changed` clean.
