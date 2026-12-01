# TDD Test List — 474: nullary generic union leaf hashCode disagrees with ==

Feature: a nullary (fieldless) union leaf emits `==` as `other is <Leaf>` (blind
to the type argument) but emitted `hashCode` as `runtimeType.hashCode`, which
*includes* the type argument. So `AsyncSliceIdle<int>() == AsyncSliceIdle<String>()`
was `true` while their hashCodes differed, breaking `a == b => a.hashCode ==
b.hashCode` and letting a `Set`/`Map` hold both as distinct keys. The emitter
(`polymorphic_class_emitter.dart`) now splits the fieldless case in
`_nullaryHashCode`: a **generic** nullary leaf hashes to a per-class constant
(`'<CleanName>'.hashCode`) independent of `T`; a **non-generic** nullary leaf
keeps `runtimeType.hashCode`, whose `runtimeType` carries no type argument and
is therefore already consistent with `==`.
Companion to `specs/474-nullary-generic-hashcode/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A generic nullary union leaf hashes consistently with `==` across element types: `AsyncSliceIdle<int>() == AsyncSliceIdle<String>()` and their hashCodes are equal (the `a == b => a.hashCode == b.hashCode` contract) | `zorphy/test/generation/issue_474_nullary_generic_hashcode_test.dart` | DONE |
| 2 | A non-generic nullary leaf keeps `runtimeType.hashCode`: a `$StatusIdle` / `$StatusNone` pair under a non-generic `$Status` root asserts `==`, equal hashCodes, `Set` collapse of distinct instances, and non-collision against the sibling leaf | `zorphy/test/generation/issue_474_nullary_generic_hashcode_test.dart` | DONE |

## Notes

- The RED is the hashCode assertion on the generic nullary-leaf case: against
  the base (unfixed) emitter — `_nullaryHashCode` stubbed back to a bare
  `'runtimeType.hashCode'` — it fails while the non-generic case the fix
  preserves still passes.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.