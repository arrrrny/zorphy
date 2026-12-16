# TDD Cycle Log — Issue #1160 (copyWith carrier emits `as Object` for a non-nullable Object field)

Append-only evidence for the
`zorphy/lib/src/emission/polymorphic_class_emitter/class_value_members.dart`
change carried by `fix/issue-1160`. Companion tests: the extended regression
`zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart` (its
`$Widget` fixture now carries a non-nullable `Object` field) and the mirrored
pair `zorphy/test/emission/polymorphic_class_emitter/class_value_members_test.dart`.

The defect: the carrier widens every parameter to `Object?` and rebuilds with
`x == null ? _value.x : x as <declared>`. That `== null` check PROMOTES `x` to
non-null, so for a non-nullable `Object` field the emitted `x as Object` cannot
narrow and `dart analyze --fatal-infos` rejects the generated part with
`unnecessary_cast`.

---

## Cycle 1 — RED: the analyze probe fails against the pre-fix carrier

**Test-first step.** The `_objectField` fixture gained
`Object get nonNullablePayload;` before the carrier was corrected; the probe
composes the part and runs `dart analyze --fatal-infos` on it.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1152_object_field_unnecessary_cast_test.dart`
  → `00:06 +1 -1: Object? field casts (#1152) the emitted Object? part analyzes clean under --fatal-infos [E]` and `Some tests failed.`; the analyzer output:
  - `warning - emitted.dart:216:13 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
  - the generated carrier line: `: nonNullablePayload as Object,`

**GREEN step.** The carrier's rebuild argument now skips the cast when the
promoted value's target is the non-nullable top type `Object`; every other
target still goes through `narrowingCast`, and the non-promoted sites (the
field-detail setter's `value as Object`) are untouched.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/issue_1152_object_field_unnecessary_cast_test.dart`
  → `00:05 +2: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter/class_value_members_test.dart`
  → `00:00 +3: All tests passed!`
