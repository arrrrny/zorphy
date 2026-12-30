# TDD Cycle Log — 1435: admit `Uri`/`Duration` in the intent encodability gates

Feature: admit `Uri` and `Duration` as `@ZorroIntent` field types, matching the
#1115 boundary wire codecs (`_Shape.duration` / `_Shape.uri`), while keeping
master's `DateTime` allowlist entry from #1453. Both Layer-0 gates must agree
(repo rule 5): the validator's `canonicalJsonTypeNames` allowlist
(`zorphy/lib/src/canonical_json.dart`) and the resolver's `_intentEncodability`
(`zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart`).

Changed lib paths (this PR, non-whitespace):
- `zorphy/lib/src/canonical_json.dart` — add `Duration` and `Uri` to
  `canonicalJsonTypeNames` (keep `DateTime`).
- `zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart` — add
  `Duration`/`Uri` to the `_intentEncodability` scalar allowlist (keep
  `DateTime`).

## RED — the positive admission test fails before the allowlist change

The contract test
`zorphy/test/validator/archetype_validator_test.dart` →
`#1435 Uri/Duration admitted accepts @ZorroIntent fields typed Uri, Uri?,
Duration, Duration?, List<Uri> and Map<String, Duration> with zero ZORPHY_E004`
asserts zero `ZORPHY_E004` for those types. Against the pre-admission lib
(`origin/master`, which lacks the `Duration`/`Uri` allowlist entries) it fails.

**RED evidence (commands run):**

```bash
# swap in the pre-admission lib (origin/master) for the two changed files
git show origin/master:zorphy/lib/src/canonical_json.dart > zorphy/lib/src/canonical_json.dart
git show origin/master:zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart > zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart
dart test -j 2 test/validator/archetype_validator_test.dart
```

  → `00:00 +24 -1: Some tests failed.` — the single failure is the #1435
  positive admission test, which now sees `ZORPHY_E004` on `Duration`/`Uri`:

```text
00:00 +22 -1: ZorphyArchetypeValidator — #1435 Uri/Duration admitted accepts @ZorroIntent fields typed Uri, Uri?, Duration, Duration?, List<Uri> and Map<String, Duration> with zero ZORPHY_E004 (#1435) [E]
  Expected: false
    Actual: <true>
  test/validator/archetype_validator_test.dart 481:9
00:00 +24 -1: Some tests failed.
```

## GREEN: the same suite passes with the allowlist updated

Restore the PR lib versions (the `Duration`/`Uri` allowlist entries), re-run:

```bash
dart test -j 2 test/validator/archetype_validator_test.dart
```

  → `00:00 +25: All tests passed!` — all 25, including the two negative
  controls that `dynamic` and a raw `@ZorroEntity` still emit `ZORPHY_E004`
  for (the admission did not over-open).

## Note on the master-side Duration-rejection tests (this fixes round)

Three pre-existing tests used `Duration` as their non-canonical example; now
that `Duration` is canonical they were re-baselined to a still-non-canonical
plain class (`Payload`) so the flagging assertions keep their coverage, and
the three `d.code == 'ZORPHY_E004'` comparisons (broken by #1453's refactor of
`ZorphyDiagnostic.code` from String to enum) were corrected to `.codeName`,
matching the rest of the file. Those are test-file changes in this PR; the
lib behaviors above are what the RED/GREEN cycle records.
