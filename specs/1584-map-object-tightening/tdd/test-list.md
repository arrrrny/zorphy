---
feature: 1584-map-object-tightening
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# TDD Test List — 1584: Map object tightening

The behavior-preserving type tightening has acceptance evidence in `tdd/cycle-log.md`; the source reads the real tightened files and rejects loose `dynamic` annotations.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | the seven named JSON/CLI/query sources contain no loose `Map<String, dynamic>` or bare `dynamic` type annotations | #1584 | static | DONE | `zorphy/test/map_object_tightening_test.dart` |
| A2 | `ZorphyDescriptorField` remains the descriptor-facing alias of `Field` and preserves name/read/write behavior | #1584, #1667 | unit | DONE | `zorphy_annotation/test/query/field_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `JsonToEntity`, JSON pipeline, import resolver, update commands, project validator, and `Sort.toJson` expose `Object?` rather than loose `dynamic` in the named surfaces | #1584 | static | DONE | `zorphy/test/map_object_tightening_test.dart` |
| N2 | `ZorphyDescriptorField` is usable in descriptor and const contexts while preserving `Field.name`, `getValue`, and `setValue` | #1667 | unit | DONE | `zorphy_annotation/test/query/field_test.dart` |

## Out of scope

- A repository-wide `dynamic` cleanup in baselined or public surfaces not named by #1584.
- Runtime behavior changes: this PR only tightens static types and adds the descriptor-facing alias.

## Verification commands

- `cd zorphy && dart test -j 2 test/map_object_tightening_test.dart`
- `cd zorphy_annotation && dart test -j 2 test/query/field_test.dart`
