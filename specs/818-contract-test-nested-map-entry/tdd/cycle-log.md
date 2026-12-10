# Issue #818 — the contract test's nested map-entry path: TDD cycle log

Feature: for a field typed `Map<String, V>` the emitted contract test asserts the
**entry** path as well as the field path — `field.path == '/buckets/entry'`,
not only `field.path == '/buckets'`. The row is emitted only when the map is
`String`-keyed and at least one value survives; a non-`String` key has no entry
path to pin, so the row is omitted rather than emitted empty.

Each cycle is RED first (a command whose output is recorded) then GREEN (the same
command after the change that satisfies it). Every command was run from the
`zorphy/` package directory.

---

## Cycle 1 — the entry row exists only when the implementation emits it

The three tests below are the whole feature: the row for a `String`-keyed map,
the omission for a non-`String` key, and the offending pointer inside a
map-typed field. With the emitter reverted to master's copy — the tests kept —
all three fail, which is what makes the record evidence rather than a claim.

**RED evidence (commands run):**

```
$ git checkout origin/master -- zorphy/lib/src/contract_test/contract_test_ast_emitter.dart
$ dart test test/contract_test/contract_test_ast_emitter_test.dart
              '}\n'
              ''
     Which: does not contain '.path == \'/buckets/entry\''

  package:matcher                                               expect
  test/contract_test/contract_test_ast_emitter_test.dart 401:7  main.<fn>.<fn>

00:00 +15 -3: Some tests failed.

Failing tests:
  test/contract_test/contract_test_ast_emitter_test.dart: ContractTestAstEmitter emits an entry row only for map-typed, String-keyed fields
  test/contract_test/contract_test_ast_emitter_test.dart: ContractTestAstEmitter omits the entry row for a map whose key is not a String
  test/contract_test/contract_test_ast_emitter_test.dart: ContractTestAstEmitter pins the offending entry path inside a map-typed field
dart test test/contract_test/contract_test_ast_emitter_test.dart → 00:00 +15 -3: Some tests failed.
```

**GREEN (same command, emitter restored):**

```
$ git checkout HEAD -- zorphy/lib/src/contract_test/contract_test_ast_emitter.dart
$ dart test test/contract_test/contract_test_ast_emitter_test.dart
00:00 +18: All tests passed!
```

The 74 → 76 assertion count is the three new tests plus the row they pin; the
emitter change is the 84 lines that build the entry-path literal, and nothing
else in `contract_test/` moved.
