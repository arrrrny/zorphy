# TDD Test List — 1160: the copyWith carrier stops casting a non-nullable `Object` field

Feature: the generated `copyWith` carrier widens every parameter to `Object?`
and rebuilds with `x == null ? _value.x : x as <declared>`. The `== null`
check promotes `x` to non-null, so for a non-nullable `Object` field the
emitted `x as Object` cannot narrow and `dart analyze --fatal-infos` rejects
the generated part with `unnecessary_cast`. The carrier now skips the cast
when the promoted value's target is the non-nullable top type `Object`.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
| --- | --- | --- | --- |
| 1 | a non-nullable `Object` field is rebuilt without an `as Object` cast | `zorphy/test/emission/polymorphic_class_emitter/class_value_members_test.dart` | green |
| 2 | the emitted part for a `$Widget` fixture carrying a non-nullable `Object` field analyzes clean under `--fatal-infos` | `zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart` | green |
| 3 | every other carrier target still casts to its declared type | `zorphy/test/emission/polymorphic_class_emitter/class_value_members_test.dart` | green |
| 4 | a nullable `Object?` field keeps the sentinel form and no cast | `zorphy/test/emission/polymorphic_class_emitter/class_value_members_test.dart` | green |
