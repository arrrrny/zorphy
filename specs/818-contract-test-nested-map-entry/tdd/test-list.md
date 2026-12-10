# TDD Test List — 818: the contract test's nested map-entry path

Feature: for a field typed `Map<String, V>` the emitted contract test asserts the
**entry** path as well as the field path — `field.path == '/buckets/entry'`, not
only `field.path == '/buckets'`. The row is emitted only when the map is
`String`-keyed and its value type can actually reject a value; a non-`String`
key has no entry path to pin, and a value type that accepts everything has no
failing case, so in both shapes the row is omitted rather than emitted empty.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `String`-keyed map whose values survive emits an entry row pinning `'/buckets/entry'`, and the flat field row keeps its own pointer | `zorphy/test/contract_test/contract_test_ast_emitter_test.dart` (`emits an entry row only for map-typed, String-keyed fields`) | DONE |
| 2 | A map whose key is not a `String` omits the entry row — there is no entry path to pin | `zorphy/test/contract_test/contract_test_ast_emitter_test.dart` (`omits the entry row for a map whose key is not a String`) | DONE |
| 3 | A map whose value type accepts every value (`Map<String, Object?>`) omits the entry row, because a row that can never fail is a false contract | `zorphy/test/contract_test/contract_test_ast_emitter_test.dart` (`omits the entry row for a map every value survives`) | DONE |
| 4 | A failing map-typed field reports the offending entry path, not only the field path | `zorphy/test/contract_test/contract_test_ast_emitter_test.dart` (`pins the offending entry path inside a map-typed field`) | DONE |

## Not in this PR (named, not silently dropped)

- **Entry rows for non-`String` keys.** A `Map<int, V>` (or any non-`String`
  key) has no textual entry path this emitter can express, so the row is
  omitted by design rather than approximated. Widening it needs a key-path
  encoding the contract test does not have.
- **Entry rows for nested non-map archetypes.** A nested archetype the emitter
  cannot expand keeps its flat row; the nested-entry surface is map-specific.
