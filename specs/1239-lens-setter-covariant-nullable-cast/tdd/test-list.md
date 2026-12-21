# TDD Test List — 1239: the lens setter casts a covariant-narrowed field to the leaf type

Feature: the lens setter's dispatch arm cast every write to the ROOT's
declared field type, so a leaf that covariant-narrows an inherited nullable
field (`$Animal? pet` → `$Dog? pet`) emitted `value as Animal?` into
`Dog.copyWith(pet: Dog?)` and the composed part failed with
`argument_type_not_assignable`. `_rebuild` now takes the static type of the lens
value and `_writeCast` casts to the RECEIVER's declaration, read nearest-first
from `_visibleFields`, skipping the cast when the types already agree.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The emitted dispatch arm casts to the leaf's declaration: `Dog _node => _node.copyWith(pet: value as Dog?)` | `zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart` | DONE |
| 2 | The composed part analyzes clean under `--fatal-infos` (no `argument_type_not_assignable`) | `zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart` | DONE |
| 3 | The setter's cast target and the no-cast-when-equal rule are asserted at the unit level | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |
| 4 | The touched `resolvePath`/`JsonPointerEmitter` slice stays green (contract tests included) | `zorphy/test/emission/json_pointer_emitter_test.dart`, `zorphy/test/runtime/json_pointer_emitter_test.dart`, `zorphy/test/runtime/issue_1025_field_wire_metadata_runtime_test.dart`, `zorphy/test/runtime/zorphy_contract_spec_survivors_test.dart`, `zorphy/test/generation/issue_230_v3_lenses_e2e_test.dart`, `zorphy/test/audit/deterministic_structural_guards_test.dart`, `zorphy/test/contract_test` | DONE |

## Not covered by a test, and why

- Nothing outstanding: `dart analyze --fatal-infos` on the emitter and both test
  files reports no issue (see `tdd/cycle-log.md`).
