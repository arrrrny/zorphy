# 1177 — mutation ratchet: survivors in the promoted batch

## Problem

The ratchet promoted a batch into the mutation scope and the sweep came back
with survivors, so it reverted the promotion. The report names ten survivor
blocks (nine distinct mutants) in
`zorphy/lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart`:
the collection field-formal warning's `&&` and its `!= null` type test, the
positional count `+` and the optional index `-`, the const-redirect `&&`, the
negated assignability check, and the three null-side mutations of
`_assignableType`'s `from == null || to == null`.

## Root cause

Per `AGENTS.md` rule 8 a survivor is a **missing assertion** or a source shape
that hides the change — never a new backlog entry. The paired test
(`zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart`)
asserted the happy redirect and two skip paths, but no case made each half of
the warning condition, the positional arithmetic, the constness comparison, the
assignability negation or the null-type rule individually observable: every
mutant left the emitted text unchanged in the cases the file covered.

## Fix

Extend the paired test with one targeted case per survivor, each chosen so the
mutated operator changes the EMITTED text (or makes the emitter index past its
list), never so an unrelated skip keeps the test green:

- the collection warning is asserted present for a collection field formal and
  absent when exactly one half of the condition holds (non-collection field
  formal; plain collection parameter);
- `positionalCount` counts required AND optional positionals, and
  `positionalAt` indexes the optional list past the required one;
- a const redirect to a const target is emitted;
- a wrong-typed forwarded argument is skipped;
- a null type is assignable on either side.

The mutation ladder grades this file through its
`dart test -j 2 test/emission/polymorphic_class_emitter` rung.

## Scope

In scope: the paired test assertions. Out of scope: the source file (no shape
change was needed), the manifest, the backlog, the weights table and every
exclusion. The file's census measures 53 mutants; the ratchet's run reported
only the survivor lines, and a one-file sweep of those lines (18 mutants)
through the ladder's `dart test -j 2 test/emission/polymorphic_class_emitter`
rung detects all 18 (`0/18`, quality A).
