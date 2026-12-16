# TDD Test List — 1152: no `as Object?` cast on a widened `Object?` field

Feature: a field declared `Object?` is already the top type, so every write path
(JSON-pointer lens, subtype lens, copyWith carrier, descriptor rebuild, key
decode, patch apply) emits the value without a narrowing cast, and the composed
part analyzes clean under `dart analyze --fatal-infos`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A library with an `Object?` field (plain entity, subtype-only field, `Object?` principal key, intent) composes with no literal `as Object?` on any write path | `zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart` | COMPLETE |
| 2 | The plain entity's composed part analyzes clean under `dart analyze --fatal-infos` (no `unnecessary_cast`) | `zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart` | COMPLETE |
| 3 | The intent copyWith carrier emits no `as Object?` for a top-typed field | `zorphy/test/emission/intent_emitter/class_members_copy_with_test.dart` | COMPLETE |
| 4 | `fieldCastExpression` omits the cast when the target type is the top type `Object?` | `zorphy/test/runtime/helpers_evaluated_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the assertions landed before the
emitter change (17 literal `as Object?` emissions and the `unnecessary_cast`
warnings were the RED), and the run that first passed them is recorded there.
