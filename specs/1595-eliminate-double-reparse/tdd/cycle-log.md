# TDD Cycle Log — #1595 (removeField single parse + _visibleFields memoization)

Scope: `zorphy/lib/src/cli/entity_creator.dart` (`removeField`) and
`zorphy/lib/src/emission/json_pointer_emitter_internal.dart` (the
`_JsonPointerFields._visibleFields` memo, part of `json_pointer_emitter.dart`).
Branch `feat/issue-1595`.

This is a **behaviour-preserving** refactor: both changes are output-identical
to the code they replace (the reused getters equal the re-parsed getters; the
memo returns exactly the pure function's result). There is no behavioral RED to
capture, so the RED evidence is the brief's line-scoped alternative — a
mutation sweep of the changed operator plus a behaviour-preserving mutation
comparison — recorded honestly below, including the full-file baseline that
contains pre-existing survivors in methods this PR does not touch.

---

## Cycle 1 — RED: line-scoped operator kill (the one changed operator)

The change to `entity_creator.dart` introduces exactly one new output-affecting
operator: `.where((field) => field.name != fieldName)` in `removeField`. To
prove it is asserted (no mutant survives), the operator was flipped to `==` and
the new regression run:

```bash
cd zorphy && dart test -j 2 test/cli/entity_creator_remove_field_reuse_test.dart
```

with `field.name != fieldName` temporarily changed to `field.name == fieldName`
(in the working tree, then restored):

```text
00:00 +0 -1: removing a middle field leaves the exact remaining getters, in order [E]
  Expected: ['name', 'email']
    Actual: ['id']
00:00 +0 -1: removing the last field leaves the earlier getters intact [E]
  Expected: ['id', 'name']
    Actual: ['email']
00:00 +0 -2: a multi-variable field declaration is not a getter and survives a getter removal
...
```

The flipped operator is caught by the new regression — the changed operator is
asserted, so no mutant on it survives. (Working tree restored to the fix
immediately after; `git diff HEAD` on the file was empty again.)

## Cycle 2 — **RED evidence (behaviour-preserving):** full-file sweep, base vs head

Line-scoped mutation on the changed source, `zorphy/lib/src/cli/entity_creator.dart`,
with the entity_creator tests (base: original tests; head: original + the new
regression). Command form (from the `zorphy/` package):

```bash
dart run zuraffa_mutation_test --allow-local-full -f all -o <out> mutation-scope-1595.xml
# scope <files> = lib/src/cli/entity_creator.dart
# command = dart test -j 2 test/runtime/entity_creator_test.dart test/cli/entity_creator_test.dart [test/cli/entity_creator_remove_field_reuse_test.dart]
```

**Base** (`origin/master`, original `removeField` with the re-parse, original
tests):

```text
Total tests: 64
Undetected Mutations: 7 (10.94%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: B
```

The 7 survivors are at lines 78/80 (`createEnum` wire parsing), 293/376
(`addVariant` duplicate-check / result fields), 428 (`addIndex` duplicate-check)
and 578 (`parseSubtypeSpec`) — **all in methods this PR does not touch**. None
is in `removeField`, the method this PR changes. They are pre-existing
coverage gaps on the base branch, unrelated to #1595.

**Head** (fixed `removeField` — re-parse removed, filter added — plus the new
regression):

```text
Total tests: 64
Undetected Mutations: 7 (10.94%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: B
```

The 7 are the SAME pre-existing survivors as base (lines 78/80/293/376/428/578,
all in untouched methods). The refactor is **coverage-neutral**: it introduces
no new survivor (the one new operator `!=` is killed — Cycle 1) and eliminates
none in the full file because the redundant re-parse it removes had **no**
undetected mutants on base (the existing removeField tests fully covered it;
base and head both show 0 survivors in the removeField region). The full-file
count therefore does not reach 0.00% — not because of this change, but because
the 7 residuals are pre-existing gaps in `createEnum`/`addVariant`/`addIndex`/
`parseSubtypeSpec`, which #1595 does not touch and closing them would be scope
creep (and the repo's mutation-ratchet tracks those backlog separately).

## Cycle 3 — the memoization (`json_pointer_emitter_internal.dart`)

`_visibleFields` is memoized per emitter instance via a `putIfAbsent` cache; the
IR is immutable for the emitter's lifetime, so the cached map equals the pure
function's result. This is a pure optimization with no output-affecting
branch/operator — the brief's alternative applies (there is no output-affecting
changed operator to kill; "always recompute" is an equivalent mutant by
construction, since it returns the same value). Correctness of the memo is
asserted by the new paired suite
`test/emission/json_pointer_emitter_internal_test.dart` (inherited-via-`superTypes`
visibility, inherited pointer consts, subtype-only dispatch) — all green on
base and head, so a mis-keyed/stale cache would fail them (anti-mask).

## No-regression checks

```bash
cd zorphy && dart test -j 2 \
  test/cli/entity_creator_remove_field_reuse_test.dart \
  test/cli/entity_creator_test.dart \
  test/emission/json_pointer_emitter_internal_test.dart \
  test/emission/json_pointer_emitter_test.dart
```

All green (see PR body for the exact summaries). Package-wide
`dart analyze --fatal-warnings` shows 100 issues, all in files this PR does not
touch (`test/audit/_golden_matrix_probe.dart`, `example/`, pre-existing infos in
`lib/src/parser/hierarchy_resolver.dart`, etc.); the four touched files analyze
clean ("No issues found!").