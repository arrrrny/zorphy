# TDD Test List — 1229: harden `Filter.matches`

Backfilled from `tdd/cycle-log.md` (issue #1243). Every row traces to a real
test; each cycle's RED/GREEN evidence lives in the cycle log (row 14 is the
memoization guard, green-only by design, and row 9 was green in cycle 1 without
a named RED failure).

Feature: `Filter.matches` reads a descriptor's fields defensively and compares
collections deeply. `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains`, `InList`,
`Nested` and `Has` never throw a raw `TypeError`; a getter-less field is a named
`StateError`; comparisons are type-safe and structural; `toJson` always returns
`Map<String, Object?>`.

- Source: `zorphy_annotation/lib/src/query/filter.dart`
- Tests: `zorphy_annotation/test/query/filter_test.dart` (all commands run from
  `zorphy_annotation/`)

## Cycle 1 → tests

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A getter-less field through `Eq`, `Neq`, `Gt`, `Gte`, `Lt`, `Lte`, `Contains` or `InList` throws a `StateError` naming the field | `a getter-less field is a descriptive StateError` › `Eq, Neq, Gt, Gte, Lt, Lte, Contains and InList name the field` | DONE |
| 2 | `Gt` with an `int` against a `String` is false, never a `TypeError` | `comparable filters never throw on mismatched types` › `int against String is false for all four boundaries` | DONE |
| 3 | `Gt` with a `String` against a `num` is false | `comparable filters never throw on mismatched types` › `String against num is false for all four boundaries` | DONE |
| 4 | `Gt` with a `DateTime` against a `num` is false | `comparable filters never throw on mismatched types` › `DateTime against num is false for all four boundaries` | DONE |
| 5 | `Eq` compares equal-content `List`, `Map` and `Set` values structurally | `collection equality is deep` › `Eq compares List, Map and Set values structurally` | DONE |
| 6 | `Neq` is the deep-equality negation | `collection equality is deep` › `Neq is the deep-equality negation` | DONE |
| 7 | `InList` compares collection elements deeply | `collection equality is deep` › `InList compares collection elements deeply` | DONE |
| 8 | `Eq` on maps whose keys differ but values match is false | `collection equality is deep` › `Map equality compares keys, not only values` | DONE |
| 9 | Every filter and override's `toJson` returns `Map<String, Object?>` | `toJson speaks Map<String, Object?>` › `every filter and override returns Map<String, Object?>` | DONE |

## Cycle 2 → tests (review findings)

| # | Behavior | Test | Status |
|---:|---|---|---|
| 10 | A getter-less field through `Nested` or `Has` names the field | `a getter-less field is a descriptive StateError` › `Nested and Has name the field` | DONE |
| 11 | A `Comparable` subclass still compares with its base | `comparable filters never throw on mismatched types` › `a Comparable subclass still compares with its base` | DONE |
| 12 | Independently built cyclic collections compare without a stack overflow | `collection equality is deep` › `independently built cyclic collections compare without overflow` | DONE |
| 13 | A cyclic mismatch still reports false | `collection equality is deep` › `a cyclic mismatch still reports false` | DONE |
| 14 | Shared structure is compared once, not exponentially (memoized pairs) | `collection equality is deep` › `shared structure compares once, not exponentially` | DONE |
| 15 | `Contains` compares collection elements deeply | `collection equality is deep` › `Contains compares collection elements deeply` | DONE |
| 16 | `NaN` keeps scalar `==` semantics (unequal to itself) | `collection equality is deep` › `NaN keeps scalar == semantics` | DONE |

## Green in the same file, outside the RED record

These behaviors are asserted by the same suite but were not named as failures in
either cycle's RED evidence, so they carry no cycle-log row:

- `a present getter returning null is not a missing getter`
- `same-runtime-type values still compare`
- `int and double compare as num`
- `each boundary keeps its inclusive or exclusive edge`
- `a scalar still compares with ==`
- `an identical self-referential collection terminates`
- `the JSON shape is preserved`

## Verification commands

- `dart test -j 2 test/query/filter_test.dart` → `00:00 +23: All tests passed!`
  (cycle 2 green)
- `dart analyze --fatal-infos lib/src/query/filter.dart test/query/filter_test.dart`
  → `No issues found!`
- `dart format --output=none --set-exit-if-changed lib/src/query/filter.dart test/query/filter_test.dart`
  → clean
- Green slices recorded in the cycle log: `zorphy_annotation` → `00:17 +88: All
  tests passed!`; `zorphy` → `00:42 +15: All tests passed!`
