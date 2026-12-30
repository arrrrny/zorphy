# Cycle Log — 1555: a nullable enum element in a collection must emit the bare enum type

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Issue: arrrrny/zorphy#1555. PR: arrrrny/zorphy#1611.

---

## Cycle 1 — `List<Status?>` / `Map<String, Status?>` decode emitted `enumByName<Status?>(Status?.values, …)` and did not compile (U1)

**Test-first step.** Wrote the regression case
`#1555 nullable enum elements in collections List<Status?> / Map<String, Status?> compile and decode null + names`
in `zorphy/test/release/wire_capability_matrix_test.dart` (commit `0c16d9a1`)
BEFORE any production change. The fixture is the issue's reproduction reduced to
its mechanism: a `Map<String, Status?>` and a `List<Status?>` field on a
`@ZorphyEntity`, decoded through `BoundaryCodecEmitter._elementDecode`'s
`enumValue` case.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -n 1555 test/release/wire_capability_matrix_test.dart`
  (run with the pre-fix `zorphy/lib/src/emission/boundary_codec_emitter/decode_collections.dart`,
  i.e. the parent of fix commit `747fb51c`)
  → exit 1
  ```
  .dart_tool/zorphy_1555_nullable_enumNOXYWZ/program.dart:57:46: Error: Type argument 'Status?' doesn't conform to the bound 'Enum' of the type variable 'E' on 'ZorphyPatchWire.enumByName'.
     final element_labels = ZorphyPatchWire.enumByName<Status?>(Status?.values, map_labels[entry.key], path_labels, violations, mode: mode);
  00:01 +0 -1: Some tests failed.

  Failing tests:
    test/release/wire_capability_matrix_test.dart: #1555 nullable enum elements in collections List<Status?> / Map<String, Status?> compile and decode null + names
  ```

  The generated code passed the raw nullable element type as the generic
  argument and as the `.values` receiver; a nullable type is not a valid
  `T extends Enum` type argument nor a `.values` receiver.

**GREEN (after fix `747fb51c`):** the same command passes, and the full
`zorphy/test/release/wire_capability_matrix_test.dart` is 15/15. The fix uses
`staticElementType` (trailing `?` stripped) for the generic argument, the
`.values` receiver and `_enumByNameArgs`, keeping the existing null
short-circuit. For a non-nullable enum the two are identical, so behavior is
unchanged there.

**Paired test updated in the same PR:** `zorphy/test/emission/boundary_codec_emitter/decode_collections_test.dart`
(+63 lines) pins the bare `enumByName<ProbeTier>(ProbeTier.values` emission for
`List<ProbeTier?>` / `Map<String, ProbeTier?>` with the null short-circuit
retained (6/6 pass).