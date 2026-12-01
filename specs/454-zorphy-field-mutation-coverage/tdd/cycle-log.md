# TDD Cycle Log — 454: zorphy_field.dart mutation coverage

Scope: `zorphy_annotation/lib/src/zorphy_field.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/zorphy-field-baseline \
  .dart_tool/zorphy-field-mutation.xml
```

```text
Found 11 mutations in 1 source files!
Total tests: 11
Undetected Mutations: 1 (9.09%)
Timeouts: 0
Not covered by tests: 0
```

The survivor changed `byPointer` from exact equality to inequality.

## Cycle 2 — RED evidence

Added ten evaluated runtime tests covering metadata/accessors, type erasure,
lenses, predicate factories, comparable and string options, sort direction,
nested values, and pointer lookup. Temporarily applying the baseline's `!=`
mutant made the pointer test fail:

```bash
cd zorphy && dart test -j 2 test/runtime/zorphy_field_evaluated_test.dart \
  --plain-name 'byPointer returns the first exact match or null'
```

```text
00:00 +0 -1: byPointer returns the first exact match or null [E]
  Expected: same instance as ZorphyField<({String id, String? note, double price}), Object?>:<id(/id)>
    Actual: ZorphyField<({String id, String? note, double price}), Object?>:<price(/price)>
00:00 +0 -1: Some tests failed.
```

Command result: `cd zorphy && dart test -j 2 test/runtime/zorphy_field_evaluated_test.dart --plain-name 'byPointer returns the first exact match or null'` → `00:00 +0 -1: Some tests failed.`

The source was restored immediately after recording RED evidence.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **10/10 tests** on unmodified source.

```bash
dart run mutation_test -f xunit -o .dart_tool/zorphy-field-final \
  .dart_tool/zorphy-field-mutation.xml
```

```text
Found 11 mutations in 1 source files!
OK: 0/11 (0.00%) mutations were not detected!
Total tests: 11
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **510 tests passed** on a clean post-sweep rerun;
- annotation suite: **147 tests passed** on a clean post-sweep rerun;
- mutation gate suite: **12 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.

## Aggregate status

Pending CI for the full scope including `zorphy_field.dart`.
