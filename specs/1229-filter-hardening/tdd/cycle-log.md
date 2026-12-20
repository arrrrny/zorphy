# TDD Cycle Log — 1229: harden `Filter.matches`

Source: `zorphy_annotation/lib/src/query/filter.dart`
Tests: `zorphy_annotation/test/query/filter_test.dart`
(all commands run from `zorphy_annotation/`)

---

## Cycle 1 — getter-less fields, mismatched comparables, shallow collections

**RED evidence:**

- `dart test -j 2 --reporter expanded test/query/filter_test.dart`
  → `00:00 +8 -8: Some tests failed.`
  - getter-less field through `Eq`:
    `Expected: throws <Instance of 'StateError'> with message: contains 'missing'`
    / `Which: threw _TypeError:<Null check operator used on a null value>`
  - `Gt` with `int` against `String`:
    `type 'String' is not a subtype of type 'num' of 'other'`
  - `Gt` with `String` against `num`:
    `type 'int' is not a subtype of type 'String' of 'other'`
  - `Gt` with `DateTime` against `num`:
    `type 'int' is not a subtype of type 'DateTime' of 'other'`
  - `Eq` on two equal-content list instances: `Expected: true` / `Actual: <false>`
  - `Neq` on two equal-content list instances: `Expected: false` / `Actual: <true>`
  - `InList` on an equal-content list: `Expected: true` / `Actual: <false>`
  - `Eq` on maps whose keys differ but values match: `Expected: false` / `Actual: <true>`

**GREEN step.** `_readField` reads a descriptor's getter and throws a
`StateError` naming `field.name` when it is absent; `_compare` returns null
unless the operands share a runtime type or are both `num`; `_deepEquals`
compares `List`/`Map`/`Set` structurally (with an `identical` fast path);
`Eq`, `Neq` and `InList` use it, and every `toJson` returns
`Map<String, Object?>`.

**GREEN evidence:**

- `dart test -j 2 test/query/filter_test.dart` → `00:00 +16: All tests passed!`
- `dart analyze --fatal-infos lib/src/query/filter.dart test/query/filter_test.dart`
  → `No issues found!`
