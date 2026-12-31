# TDD Cycle Log — 1574: harden Sort.compare, Has.matches deep equality, ZorphyLens RFC 6901 docs

Source: `zorphy_annotation/lib/src/query/sort.dart`, `zorphy_annotation/lib/src/query/filter/leaf_filters.dart`, `zorphy_annotation/lib/src/lens.dart` (with the shared safe read moved to `zorphy_annotation/lib/src/query/field.dart`).
Tests: `zorphy_annotation/test/query/sort_test.dart`, `zorphy_annotation/test/query/filter_test.dart`.
(all commands run from `zorphy_annotation/`)

The issue is a bug: `Sort.compare` dereferenced `field.getValue!` (throwing a
null-check `_TypeError` on a getter-less field) instead of the shared safe read,
and `Has.matches` used shallow `List.contains` (identity `==`) so structurally
equal-but-not-identical nested collections did not match. The lens change is
documentation only (RFC 6901 escaping guidance on `ZorphyLens.path`).

---

## Cycle 1 — Sort.compare uses the shared safe field read (StateError, not TypeError)

**RED evidence:**

- `dart test -j 2 test/query/sort_test.dart`
  → `00:00 +4 -1: v2 Sort.compare getter-less field throws the descriptive StateError, not a null-check TypeError [E]`
  - `Expected: throws <Instance of 'StateError'> with message: contains 'noGetter'`
  - `Which: threw _TypeError:<Null check operator used on a null value>` at `sort.dart 27:32 Sort.compare` — not a `StateError`.

**GREEN step.** The private `_readField` moved to `field.dart` as the public shared `readField` (both `sort.dart` and `filter.dart` already import `field.dart`, so no new imports); `Sort.compare` reads via `readField(field, a/b)`; `filter.dart`'s private copy was removed and its six call sites retargeted, so there is one implementation. A getter-less field now throws the same descriptive `StateError` naming the field that every other filter throws.

**GREEN evidence:**

- `dart test -j 2 test/query/sort_test.dart` → `00:00 +5: All tests passed!`

---

## Cycle 2 — Has.matches compares collection elements deeply

**RED evidence:**

- `dart test -j 2 test/query/filter_test.dart`
  → `00:00 +28 -3: Some tests failed.`
  - `Has matches collection elements deeply matches a structurally equal nested list element` — `Expected: true, Actual: <false>` (shallow `contains` used identity `==`).
  - `Has matches collection elements deeply matches a structurally equal nested set element` — `Expected: true, Actual: <false>`.

**GREEN step.** `Has.matches` now reads via `readField` and matches with
`.any((element) => _deepEquals(element, value))`, reusing the existing structural
`_deepEquals` (cycle/memo/cycle-safe, already used by `Eq`/`InList`/`Contains`).

**GREEN evidence:**

- `dart test -j 2 test/query/filter_test.dart` → `00:00 +31: All tests passed!`
- blast radius: `dart test -j 2 test/query/sort_test.dart test/query/filter_test.dart test/query/compare_test.dart` → `All tests passed!` and `dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_key_sort_test.dart test/lens_test.dart` → `All tests passed!`

---

## Note — lens.dart is documentation-only

`zorphy_annotation/lib/src/lens.dart` gains RFC 6901 escaping guidance on the
`ZorphyLens.path` doc comment (segments escape `~` as `~0` and `/` as `~1`).
No behavior changes, so there is no RED record for this item; `lens_test.dart`
stays green (the lens laws and the #1462 join normalization are unaffected).