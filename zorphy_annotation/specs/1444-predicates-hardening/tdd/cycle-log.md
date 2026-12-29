# TDD Cycle Log — 1444: zorphy predicate/sort hardening (type-safe compare, bool flags, untyped Map cycles, deep equality, list snapshots)

Scope: `zorphy_annotation/lib/src/query/compare.dart` (new), `query/sort.dart`,
`zorphy_query_predicates.dart`, `zorphy_predicates_combinators.dart`,
`zorphy_predicates_operators.dart`; paired tests `test/query/compare_test.dart`,
`test/query/sort_test.dart`, `test/zorphy_predicates_combinators_test.dart`,
`test/zorphy_predicates_operators_test.dart`, `test/zorphy_query_predicates_test.dart`,
plus `test/zorphy_field_test.dart` (updated — it asserted the #1444 bug itself).

## Cycle 1 — **RED evidence**: the reported defects reproduce on the unfixed tree

Command (unfixed tree, before any lib change):
```
dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_predicates_operators_test.dart test/zorphy_query_predicates_test.dart test/query/sort_test.dart
```
→ `00:00 +31 -10: Some tests failed.` with, e.g.:
```
test/query/sort_test.dart: v2 Sort.compare does not throw on mismatched Comparable runtime types [E]
  Which: threw _TypeError:<type 'String' is not a subtype of type 'num' of 'other'>
test/zorphy_query_predicates_test.dart: contains fromWire rejects a non-bool caseSensitive [E]
  Expected: throws <Instance of 'FormatException'>  Actual: returned <Instance of 'ZorphyContains<Item>'>   (coerced, not rejected)
test/zorphy_query_predicates_test.dart: a cyclic nested wire behind an untyped Map child ... [E]
  Expected: 0  Actual: 1   (pre-walk skipped the untyped Map child; resolveNested was called)
test/zorphy_predicates_combinators_test.dart: ZorphyAnd/ZorphyOr snapshot ... [E]   (mutable list not copied)
test/zorphy_predicates_combinators_test.dart: ZorphyKeySort does not throw on mismatched Comparable [E]   (TypeError)
... and 6 more (ZorphySort crash, ZorphySort.fromWire bool coercion, operators deep-equality, ZorphyIn snapshot)
```

## Cycle 2 — GREEN: the fixes land; every acceptance item is covered

Fixes: new shared `query/compare.dart` (`compareComparable`: num pairs + `on TypeError` → null), wired into
`_cmp` / `ZorphySort.compare` / `ZorphyKeySort.compare` / v2 `Sort.compare`; `_wireBoolFlag` rejects non-null
non-bool `descending`/`nullsFirst`/`caseSensitive` with `FormatException`; `_wireChildren` normalizes untyped
`Map` children through an identity-preserving cache so cycles still terminate; `ZorphyEquals` /
`ZorphyNotEquals` / `ZorphyIn` use cycle-safe `ZorphyCollections.equals`; `ZorphyIn` / `ZorphyAnd` /
`ZorphyOr` snapshot their lists (non-const; no in-repo `const` callers).

Commands + results:
```
dart test -j 2 test/zorphy_predicates_combinators_test.dart test/zorphy_predicates_operators_test.dart test/zorphy_query_predicates_test.dart
  → 00:00 +38: All tests passed!
dart test -j 2 test/query/sort_test.dart test/query/compare_test.dart test/query/filter_test.dart
  → 00:00 +33: All tests passed!
bash scripts/test_slices.sh --package zorphy_annotation -- <18 slice files>
  → All tests passed! (full predicate slice: touched mirrors + every test naming the changed symbols)
dart analyze <all touched lib+test paths>
  → No issues found!
dart format --set-exit-if-changed <touched paths>
  → clean (exit 0)
```
Note: `zorphy_field_test.dart:838` asserted the #1444 bug (`a non-bool nullsFirst decodes as the default`);
it now asserts `throwsFormatException` per acceptance criterion 2, aligned with the file's existing
"fromWire throws on wrong-typed values instead of coercing" test (line 502).

## Acceptance parity (1:1 with the issue's checklist, §2b)

- [x] Reuse type-safe `_compare` semantics (including `num` pair handling and `TypeError` guard) in `_cmp`, `ZorphySort.compare`, `ZorphyKeySort.compare`, and `Sort.compare`. — `query/compare.dart:compareComparable` (num pairs + `on TypeError`→null) used in all four; RED `TypeError` → GREEN no-throw.
- [x] Reject non-`null`, non-`bool` values for `descending`, `nullsFirst`, and `caseSensitive` with `FormatException`. — `_wireBoolFlag`; RED (coerced) → GREEN (throws).
- [x] Handle untyped `Map` children in `_wireChildren`. — identity-preserving cache; RED (`nestedCalls=1`) → GREEN (`nestedCalls=0`, throws before `resolveNested`).
- [x] Use cycle-safe `ZorphyCollections.equals` in `ZorphyEquals`, `ZorphyNotEquals`, and `ZorphyIn`. — operators; RED (shallow `==`) → GREEN (deep).
- [x] Snapshot mutable lists in `ZorphyIn`/`ZorphyAnd`/`ZorphyOr` and add tests for every fix. — non-const snapshotting constructors + tests; RED (mutable leak) → GREEN.
