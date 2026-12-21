# TDD Test List — 1236: nullable `copyWith` carrier emits no unnecessary cast

Feature: the shared patch's `apply` writes every field through
`PatchValue.valueOrNull` into the target's `copyWith`. For a nullable declared
type the cast cannot narrow (the `copyWith` parameter is the `Object?`
sentinel), so it is dropped and the generated part analyzes clean under
`--fatal-infos`; when a leaf covariant-narrows an inherited nullable field the
cast still narrows and is kept. Backfilled from `tdd/cycle-log.md` cycles 1–2:
this spec landed with a cycle log only, and the repo's backfill-completeness
gate requires a test list beside it (issue #392, scope B).

## Behaviors → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A nullable field inherited unchanged is written without a cast (`valueOrNull` is already the declared type) | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` (`a nullable field inherited unchanged is written without a cast`) | DONE |
| 2 | A non-nullable target still narrows `String?` → `String` | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` (`a nullable field inherited unchanged is written without a cast`) | DONE |
| 3 | The emitted part analyzes clean under `--fatal-infos` (no `unnecessary_cast`) | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` (`the emitted part analyzes clean under --fatal-infos`) | DONE |
| 4 | A nullable leaf that narrows the carrier keeps its cast and type-checks | `zorphy/test/emission/issue_1236_nullable_carrier_unnecessary_cast_test.dart` (`a narrowed nullable leaf keeps its cast and type-checks`) | DONE |
| 5 | A nullable subtype type drops the cast in the patch emitter | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart` (`a nullable subtype type drops the cast`) | DONE |
| 6 | A non-nullable subtype type keeps the narrowing cast | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart` (`a non-nullable subtype type keeps the narrowing cast`) | DONE |
| 7 | A nullable subtype type narrowed by the leaf keeps the cast | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_test.dart` (`a nullable subtype type narrowed by the leaf keeps the cast`) | DONE |
| 8 | `copyWithCarrierCast` drops the cast when the target and carrier are the same nullable type | `zorphy/test/helpers/field_cast_test.dart` (`drops the cast when target and carrier are the same nullable type`) | DONE |
| 9 | `copyWithCarrierCast` keeps the cast when a nullable target narrows the carrier type | `zorphy/test/helpers/field_cast_test.dart` (`keeps the cast when a nullable target narrows the carrier type`) | DONE |
| 10 | `copyWithCarrierCast` keeps the narrowing cast for a non-nullable target | `zorphy/test/helpers/field_cast_test.dart` (`keeps the narrowing cast for a non-nullable target`) | DONE |
