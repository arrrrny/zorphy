---
feature: 1581-decompose-six-files
loop: outside-in
spec_criteria: 6
suite_baseline: green
---
# TDD Test List — 1581: Decompose six modules

RED/GREEN evidence lives in `tdd/cycle-log.md`. The acceptance guard pins the five monolith size ceilings and verifies the already-split builder modules.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `EntityCreator` remains below the 450 LOC ceiling with its public methods preserved | #1581 | static/unit | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart`, `zorphy/test/cli/entity_creator/entity_generation_test.dart` |
| A2 | migrator `mapping.dart` remains below the 450 LOC ceiling and static-factory rewrites stay paired | #1581 | static/unit | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart`, `zorphy_migrator/test/mapping_factories_test.dart` |
| A3 | `validator.dart` remains below the 450 LOC ceiling and principal-key diagnostics stay intact | #1581 | static/unit | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart`, `zorphy/test/validator_principal_key_test.dart` |
| A4 | `json_pointer_emitter.dart` remains below the 450 LOC ceiling and pointer-resolution expressions stay intact | #1581 | static/unit | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart`, `zorphy/test/emission/json_pointer_resolution_test.dart` |
| A5 | `entity_creator/field_helpers.dart` split is below the ceiling and name helpers remain paired | #1581 | static/unit | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart`, `zorphy/test/cli/entity_creator/name_helpers_test.dart` |
| A6 | `builder_core.dart` item remains verified by the existing `#1501` split and public behavior is unchanged | #1581, #1501 | static/regression | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | each new internal part has a mirrored asserting test and the public barrel surface remains unchanged | #1581 | unit | DONE | the paired files named in the outer-loop table |
| N2 | the CQ05 acceptance guard reports no target module above 450 LOC | #1581 | static | DONE | `zorphy/test/release/cq05_target_modules_loc_test.dart` |

## Out of scope

- A full repository suite; the merge gate owns it.
- The already-split `builder_core` parts; #1501 owns that behavior.

## Verification commands

- `cd zorphy && dart test -j 2 test/release/cq05_target_modules_loc_test.dart`
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
