# TDD Cycle Log — 474: nullary generic union leaf hashCode disagrees with ==

Scope: `zorphy/lib/src/emission/polymorphic_class_emitter.dart` (`_hashCode` /
`_nullaryHashCode`).

A nullary (fieldless) union leaf emits `==` as `other is <Leaf>` — blind to the
type argument — but emitted `hashCode` as `runtimeType.hashCode`, which
*includes* it. So `const AsyncSliceIdle<int>() == const AsyncSliceIdle<String>()`
was `true` while their hashCodes differed, breaking the one-directional
contract `a == b => a.hashCode == b.hashCode` and letting a `Set`/`Map` hold
both as distinct keys.

## Cycle 1 — RED: new test against the unfixed emitter

The new `test/generation/issue_474_nullary_generic_hashcode_test.dart` was run
against the base (unfixed) emitter — `_nullaryHashCode` stubbed back to a bare
`'runtimeType.hashCode'`. The generic nullary-leaf case fails on the hashCode
assertion while the non-generic case (which the fix preserves) still passes.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/generation/issue_474_nullary_generic_hashcode_test.dart
```

  → `00:28 +1 -1: Some tests failed.` against the base (unfixed) emitter; excerpt:

```text
  if (!condition) throw StateError(message);
}

void main() {
  // The `==`/`hashCode` under test live on the LEAF, so construct the leaves
  // directly (the root's `idle()` redirects to `const AsyncSliceIdle<T>()`).
  final a = const AsyncSliceIdle<int>();
  final b = const AsyncSliceIdle<String>();
  check(a == b, 'nullary leaves of the same class must be == across T');
  check(a.hashCode == b.hashCode,
      'equal nullary leaves must hash equal across T (a == b => hash equal)');

  package:matcher                                                     expect
  test/generation/issue_474_nullary_generic_hashcode_test.dart 197:5  main.<fn>

00:28 +1 -1: Some tests failed.

Failing tests:
  test/generation/issue_474_nullary_generic_hashcode_test.dart: a nullary generic union leaf hashes consistently with ==
```

## Cycle 2 — GREEN: per-class constant hash for a generic nullary leaf

`_nullaryHashCode(node)` now splits the fieldless case: a **generic** leaf hashes
to `'<CleanName>'.hashCode` — a per-class constant independent of `T`, matching
the `==` that ignores `T` — while a **non-generic** leaf keeps
`runtimeType.hashCode`, whose `runtimeType` carries no type argument and is
therefore already consistent with `==`.

The second test pins the preserved non-generic branch: a `$StatusIdle` /
`$StatusNone` pair under a non-generic `$Status` root asserts `==`, equal
hashCodes, `Set` collapse, and non-collision against the sibling leaf. Without
it, a later change hashing a non-generic nullary leaf by instance identity would
leave this suite green while breaking the same contract for every non-generic
fieldless leaf.

**GREEN evidence (command run, output excerpted):**

```bash
dart test -j 2 test/generation/issue_474_nullary_generic_hashcode_test.dart
```

```text
00:00 +0: a non-generic nullary leaf keeps runtimeType.hashCode
00:21 +1: a nullary generic union leaf hashes consistently with ==
00:30 +2: All tests passed!
```
