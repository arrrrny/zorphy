# TDD Test List — 1229: harden `Filter.matches`

Feature: `Filter.matches` reads a descriptor's getter safely, treats operands
of mismatched runtime types as incomparable instead of throwing, and compares
collections structurally (cycles and shared structure included). Backfilled
from `tdd/cycle-log.md` cycles 1–2: this spec landed with a cycle log only, and
the repo's backfill-completeness gate requires a test list beside it (issue
#392, scope B). Every row names a test that exists and passes in
`zorphy_annotation/test/query/filter_test.dart`.

## Behaviors → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A getter-less field through `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains` or `InList` throws a descriptive `StateError` naming the field | `zorphy_annotation/test/query/filter_test.dart` (`Eq, Neq, Gt, Gte, Lt, Lte, Contains and InList name the field`) | DONE |
| 2 | A getter-less field through `Nested` or `Has` names the field in the `StateError` | `zorphy_annotation/test/query/filter_test.dart` (`Nested and Has name the field`) | DONE |
| 3 | A present getter returning `null` is not treated as a missing getter | `zorphy_annotation/test/query/filter_test.dart` (`a present getter returning null is not a missing getter`) | DONE |
| 4 | Comparable filters never throw on mismatched runtime types: `int` against `String`, `String` against `num`, `DateTime` against `num` are all false for the four boundaries | `zorphy_annotation/test/query/filter_test.dart` (`int against String is false for all four boundaries`, `String against num is false for all four boundaries`, `DateTime against num is false for all four boundaries`) | DONE |
| 5 | Same-runtime-type values still compare, `int` and `double` compare as `num`, and each boundary keeps its inclusive or exclusive edge | `zorphy_annotation/test/query/filter_test.dart` (`same-runtime-type values still compare`, `int and double compare as num`, `each boundary keeps its inclusive or exclusive edge`) | DONE |
| 6 | A `Comparable` subclass still compares with its base type | `zorphy_annotation/test/query/filter_test.dart` (`a Comparable subclass still compares with its base`) | DONE |
| 7 | `Eq`, `Neq` and `InList` compare `List`, `Map` and `Set` values structurally, `Map` equality compares keys as well as values, and scalars still use `==` | `zorphy_annotation/test/query/filter_test.dart` (`Eq compares List, Map and Set values structurally`, `Neq is the deep-equality negation`, `InList compares collection elements deeply`, `Map equality compares keys, not only values`, `a scalar still compares with ==`) | DONE |
| 8 | An identical self-referential collection terminates | `zorphy_annotation/test/query/filter_test.dart` (`an identical self-referential collection terminates`) | DONE |
| 9 | Independently built cyclic collections compare without stack overflow, and a cyclic mismatch still reports false | `zorphy_annotation/test/query/filter_test.dart` (`independently built cyclic collections compare without overflow`, `a cyclic mismatch still reports false`) | DONE |
| 10 | Shared structure compares once, not exponentially (memoized pairs) | `zorphy_annotation/test/query/filter_test.dart` (`shared structure compares once, not exponentially`) | DONE |
| 11 | `Contains` compares collection elements deeply | `zorphy_annotation/test/query/filter_test.dart` (`Contains compares collection elements deeply`) | DONE |
| 12 | `NaN` keeps scalar `==` semantics (unequal to itself) | `zorphy_annotation/test/query/filter_test.dart` (`NaN keeps scalar == semantics`) | DONE |
| 13 | Every filter and override `toJson` returns `Map<String, Object?>`, preserving the JSON shape | `zorphy_annotation/test/query/filter_test.dart` (`every filter and override returns Map<String, Object?>`, `the JSON shape is preserved`) | DONE |
