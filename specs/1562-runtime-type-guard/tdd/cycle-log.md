# TDD cycle-log — issue #1562: runtimeType guard on SetReplaceAll.operator ==

Feature: `1562-runtime-type-guard`
Branch: `fix/issue-1562`
Repo: `arrrrny/zorphy` (package: `zorphy_annotation`)
Scope: `zorphy_annotation/lib/src/set_patch_op.dart` — add the `runtimeType`
guard `SetReplaceAll.operator ==` omitted (its `SetAdd`/`SetRemove` siblings
carry it); paired test `zorphy_annotation/test/set_patch_op_test.dart`.

Red-first discipline: the behaviour was first written as a failing test, the
red output is recorded verbatim, then the smallest source change made it green.
`scripts/tdd_artifact_gate.sh` is the mechanical check; this log is its evidence.

## The defect

`SetReplaceAll.operator ==` tested `other is! SetReplaceAll<E>` with the
receiver's *static* type argument and no `runtimeType` check, so
`SetReplaceAll<num>({1}) == SetReplaceAll<int>({1})` was `true` while the
reverse was `false` (Dart generics are covariant, so `SetReplaceAll<int>` is a
`SetReplaceAll<num>`). The siblings `SetAdd`/`SetRemove` already guard with
`runtimeType == other.runtimeType`.

**RED evidence** — command (first failing run, `zorphy_annotation`, unfixed `lib/`):

```
dart test -j 2 test/set_patch_op_test.dart
```

Output (excerpt — the two new tests fail for the reported asymmetry, all 14
pre-existing tests and both new negative controls pass):

```
→ +14 -1: SetReplaceAll equality is runtimeType-guarded (issue #1562) SetReplaceAll<num>({1}) != SetReplaceAll<int>({1}) and reverse (AC1)
  Expected: false
    Actual: <true>

  test/set_patch_op_test.dart 165:7  main.<fn>.<fn>

→ +14 -2: SetReplaceAll equality is runtimeType-guarded (issue #1562) symmetry across subtype type arguments (AC2)
  Expected: false
    Actual: <true>
  SetPatchOp<num>.replaceAll({1}) == SetPatchOp<int>.replaceAll({1})

→ +16 -2: Some tests failed.
```

## GREEN

After the one-line guard (`if (other is! SetReplaceAll<E> || runtimeType != other.runtimeType) return false;`):

```
dart test -j 2 test/set_patch_op_test.dart
00:00 +18: All tests passed!
```

## Line-scoped mutant check (the file is in zorphy/mutation-scope.xml)

Flipped the guard to the wrong direction (`runtimeType == other.runtimeType`)
and re-ran the new group — all three new tests fail, so the guard is
load-bearing and no mutant of the changed branch survives the pair:

```
→ +0 -3: ... same type arguments, different contents, remain unequal (negative control)
→ +1 -3: Some tests failed.
  (AC1, AC2 and the same-type negative control all fail under the flip)
```

The fix was restored after the check (`git checkout --`).

## Scope note: the O(N²) loop and ENG03

The issue's Prescribed Implementation also asks to "replace the $O(N^2)$ loop
per ENG03". `ENG03` is defined nowhere in this repo (`git grep ENG03` → no
hits), and the loop is a deliberate shape, not incidental: the `set_patch_op.dart`
comment and `specs/1462-set-patch-unification/tdd/cycle-log.md` (§"Mutation
strength") record that the consume-copy/explicit-loop form exists so an
argument-swap equivalent mutant cannot survive — the file is graded 100% by the
mutation manifest (`zorphy/mutation-scope.xml:41`, Quality A), and
`specs/1563-deep-equality-patch-ops/tdd/cycle-log.md` states
"`SetReplaceAll` is deliberately untouched (its own #1462 order-insensitive
design)". The issue's Acceptance criteria (§2b) are the runtimeType guard and
the symmetry test, both met above; replacing the loop is not an acceptance
item and would risk reintroducing the #1462 equivalent mutant under the
manifest, so the loop is left as designed. Named reason, per the brief's
"nothing in SCOPE left TODO without a named reason".
