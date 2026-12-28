# TDD Cycle Log — 1383: cross-library sealed hierarchies compile under Dart 3

Scope: the `zorphy/lib` emitter + shared-part-builder behaviors this PR adds or
changes — cross-library parent emission as `abstract base` (not `final`) with an
unnamed constructor, per-part emission locality (each generated part references
only the nodes its own library declares), and the `builder_core.dart` reverse-import
closure that fixes cross-library leaf-ness. Exercised by
`zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` (the hermetic
probe that provisions the example fixture and asserts the generated hierarchy) and
the example's `dart analyze --fatal-infos lib/crosslib`.

## Cycle 1 — RED: cross-library hierarchy emitted `final` with no unnamed ctor (4 Dart 3 errors)

On the unfixed tree (master, pre-#1383), with this PR's regression test against
the buggy emitter, the cross-library edge does not compile:

**RED evidence (commands run, output excerpted):**

```
dart test test/generation/issue_278_cross_library_base_merge_test.dart
```
```
01:22 +7 -3: #278 cross-library base-class merge the cross-library edge compiles with zero errors and executes (#1383) [E]
  Expected: <0>
    Actual: <254>
  use_circle must execute:

  lib/intermediate.zorphy.dart:5:34: Error: The class 'Shape' can't be extended outside of its library because it's a final class.
  final class Intermediate extends Shape
                                   ^
  lib/circle.zorphy.dart:5:28: Error: The class 'Intermediate' can't be extended outside of its library because it's a final class.
  final class Circle extends Intermediate
                             ^
  lib/circle.zorphy.dart:7:9: Error: The superclass, 'Intermediate', has no unnamed constructor that takes no arguments.
    const Circle.fromTrusted({required this.color, required this.radius});
          ^^^^^^^^^^^
  lib/intermediate.zorphy.dart:7:9: Error: The superclass, 'Shape' has no unnamed constructor that takes no arguments.
  lib/intermediate.zorphy.dart:7:9: Error: The superclass, 'Shape', has no unnamed constructor that takes no arguments.
    const Intermediate.fromTrusted({required this.color});
          ^^^^^^^^^^^^^

01:22 +7 -3: #278 cross-library base-class merge the intermediate class extends the cross-library base
  Expected: 'abstract base class Intermediate extends Shape'
   Actual: 'final class Intermediate extends Shape'

01:22 +7 -3: #278 cross-library base-class merge the base library still emits its own standalone root
  (fails on the unfixed tree for the same `final`/missing-unnamed-ctor reason)

  test/generation/issue_278_cross_library_base_merge_test.dart 274:7
  → +7 -3: Some tests failed.
```

The root cause: `builder_core.dart` resolved only the downstream import closure, so
a parent with a cross-library child was classified `isConcreteLeaf` and emitted
`final` with only a `fromTrusted` ctor; and the emitters enumerated cross-library
leaves into a part that cannot declare them.

## Cycle 2 — GREEN: cross-library hierarchy compiles and executes with zero errors

After the fix (`class_spec_stage.dart` emits `abstract base` cross-library parents /
`final` leaves with unnamed ctors; per-part locality filters in every emitter;
`diff_helpers.dart` fallback arms for open parents; `builder_core.dart` reverse-import
closure):

- `dart test test/generation/issue_278_cross_library_base_merge_test.dart` → all tests pass
  (the four #1383 compile errors are gone; the hermetic probe executes `use_circle.dart`).
- `dart analyze --fatal-infos lib/crosslib` (example, no `.zorphy.dart` exclusion) → `No issues found`.
- Full merge-result gate (`./scripts/local_ci.sh`): full-gate validation is
  PENDING in this record — it carries the focused evidence above only; the
  merge-task gate run records the actual result and revision.

No behavior-preserving (mutation-sweep) RED shape is needed here: this is a real
behavior change (emitted class modifiers + constructor chaining), recorded as a
test-failure RED above.

## Cycle 3 — RED → GREEN: patch / descriptor / rebuild locality fixes (PR #1391 round 3)

RED (pre-fix behavior, from review finding #1391 and the emitters before this
cycle's fixes):

- `polymorphic_patch_emitter/method_helpers.dart` `_intermediateApplyMethod`: an
  intermediate with no local leaves emitted only a throw, so an empty patch
  applied to a foreign target raised `ArgumentError` instead of returning the
  target.
- `entity_descriptor_generator/type_helpers.dart` `_hasLocalPatch` used
  `allConcreteLeaves` (and returned `true` unconditionally single-library), so a
  root whose only local leaf sat under a generic node could get a descriptor for
  a patch the patch walk did not emit (generated part would not compile), and
  the single-library path did not gate on the patch-walk leaf set at all.
- `json_pointer_emitter.dart` `_rebuild` classified ANY uncovered leaf as a
  foreign gap (`leaves.length < allLeaves.length`), so a COMPUTED member on a
  local leaf (no `copyWith` parameter) threw instead of preserving the
  computed-getter no-op.

FIX (this cycle, minimal diffs):
- `method_helpers.dart`: empty-leaf branch emits `if (isEmpty) return target;`
  before the loud throw; non-empty patches still throw.
- `type_helpers.dart`: `_hasLocalPatch` gates on `_concreteLeavesBelow(node)`
  (the patch-walk leaf set, pruning generic children); single-library returns
  true only when non-empty.
- `json_pointer_emitter.dart`: `foreignGap` is now a FOREIGN (locality) omission
  only; computed-member omissions on local leaves no-op (`_ => root`); foreign
  receivers still throw.

GREEN (focused, after the fixes — all green):
- `dart test test/emission/polymorphic_patch_emitter/method_helpers_test.dart
  test/emission/polymorphic_patch_emitter/member_stage_test.dart` → all pass.
- `dart test test/emission/entity_descriptor_generator/type_helpers_test.dart
  .../sections_a_test.dart .../sections_b_test.dart
  test/emission/polymorphic_class_emitter/class_spec_stage_test.dart` → all pass
  (the two-node hierarchy fixture wired via both `directSubTypes`/`superTypes`).
- `dart test test/emission/json_pointer_emitter_test.dart
  test/emission/issue_972_computed_getter_test.dart` → all pass (#972 computed
  getter no-op retained; foreign locality throw retained).
- `dart analyze` on the three changed libraries → no issues.
- The computed-no-op path is additionally covered end-to-end by
  `issue_972_computed_getter_test.dart` (slice C green); a dedicated
  computed-marking fixture in `json_pointer_emitter_test.dart` would need a
  helper extension (recorded here rather than growing the pair's helpers).