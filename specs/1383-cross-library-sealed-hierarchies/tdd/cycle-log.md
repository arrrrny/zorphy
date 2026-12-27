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