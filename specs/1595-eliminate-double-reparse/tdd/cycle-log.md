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

## Cycle 2 — **RED evidence** — the removeField getter-filter (setter-first) regression

The #1595 refactor made `removeField` reuse a single parse and filter the remaining
getters by name, but that name filter removed the GETTER whenever the selected member
was a setter (a `set id` can appear before `String get id` in the source), so
`EntityResult.fields` lost the surviving getter — the old reparse returned it (review
of #1656). This is a behaviour change, so its RED is a test failure, not a mutation
sweep. The genuine RED is the setter-first regression, run against the PRISTINE
`entity_creator.dart` (the `selectedGetter` filter reverted, pre-`4595ca52`):

```bash
cd zorphy && dart test -j 2 test/cli/entity_creator_remove_field_reuse_test.dart --name "setter-first"
```

```text
00:00 +0 -1: removing a field whose SETTER appears first keeps the surviving getter (setter-first regression) [E]
  Expected: ['id', 'name']
    Actual: ['name']
     Which: at location [0] is 'name' instead of 'id'
  the getter named id was NOT the removed member (the setter was), so it must survive

00:00 +0 -1: Some tests failed.
```

→ `00:00 +0 -1: Some tests failed.`

The name filter applied to EVERY getter with the name instead of only the selected
member, dropping the surviving `id` getter. With the fix (filter only when the
selected member is a getter — `4595ca52`), the same test is green:

```text
00:00 +1: removing a field whose SETTER appears first keeps the surviving getter (setter-first regression)
00:00 +1: All tests passed!
```

The getter survives because the selected member was the setter, not the getter.

This replaces the previous full-file seven-to-seven survivor comparison: the #1595
refactor is coverage-neutral (the 7 residuals are pre-existing, in methods this
change does not touch, identical on base and head), so it never produced a
qualifying N→0 mutation RED. The genuine RED for the `entity_creator.dart`
removeField change is the setter-first failure above.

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