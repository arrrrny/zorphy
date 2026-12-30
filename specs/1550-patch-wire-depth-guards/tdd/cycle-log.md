# TDD Cycle Log — Issue #1550 (cycle + maxDepth guards on the patch wire)

Append-only evidence for the `zorphy_annotation/lib/src/patch_base.dart`
`PatchBase._encodeWireValue` change carried by `fix/issue-1550`. Companion test:
`zorphy_annotation/test/patch_base_test.dart` (group `4a cycle and depth guards
on the patch wire (#1550)`).

The defect (#1550): `_encodeWireValue` recursed into `Iterable`/`Map` with no
depth limit and no active-container identity set (unlike
`ZorphyIntentDigest._canonicalJson` in `intent.dart`), so a cyclic `List`/`Map`
or a payload deeper than `zorphyWireMaxDepth` (64) recursed without bound and
threw `StackOverflowError` on `toWire()` instead of a deterministic
`ArgumentError`.

---

## Cycle 1 — RED: the new guards fail against the unfixed encoder

**Test-first step.** The `4a` group was added to
`zorphy_annotation/test/patch_base_test.dart` before any `lib/` edit, driving
the real `toWire()` through the existing `_TestPatch extends PatchBase` (no
stubs).

**RED evidence**

- `cd zorphy_annotation && dart test test/patch_base_test.dart -j 2`
  → `00:00 +9 -4: Some tests failed.` against the pre-fix encoder; the four
  new guard tests fail for the exact target defect:
  - `a self-referential list throws ArgumentError, not StackOverflowError` —
    `Expected: throws <Instance of 'ArgumentError'> ... Which: threw
    StackOverflowError:<Stack Overflow>`
  - `a self-referential map throws ArgumentError` — `Which: threw
    StackOverflowError:<Stack Overflow>`
  - `a mutual list<->map cycle throws ArgumentError` — `Which: threw
    StackOverflowError:<Stack Overflow>`
  - `a payload deeper than zorphyWireMaxDepth throws ArgumentError` — expected
    `ArgumentError` (message contains `maxDepth`), but the unfixed encoder
    encoded the deep payload instead of throwing (no depth bound).
  The three controls (`a shared subtree is not a cycle…`,
  `nesting at the accepted bound…`, `a shallow payload still encodes…`) pass
  before the fix — they pin that the guards reject cycles/depth only and leave
  valid encoding intact.

**GREEN step.** `_encodeWireValue` now threads `depth`/`maxDepth`/`active` (an
identity-keyed `Set<Object>`) through the recursion and routes every container
through a new `_enterWireValueContainer` that mirrors
`ZorphyIntentDigest._enter`: it throws `ArgumentError` when `depth > maxDepth`
or when the container is already active, and the caller removes the container
in a `finally` so a shared (non-cyclic) subtree is not mistaken for a cycle.
Scalar arms and the `Function`/non-finite-double refusals are unchanged.

**GREEN evidence**

- `cd zorphy_annotation && dart test test/patch_base_test.dart -j 2`
  → `00:00 +13: All tests passed!` (all 7 new guard tests + the 6 pre-existing).
- `dart format --output=none --set-exit-if-changed lib/src/patch_base.dart test/patch_base_test.dart` → clean.
- `dart analyze --fatal-warnings` → `No issues found!`

## Mutant-survival check (patch_base.dart is in the mutation manifest)

Every branch/operator/reason string added by the fix is asserted by a test, so
no mutant survives — **predicted**, not run: the line-scoped sweep itself is
the merge gate's job (`zorphy/mutation-scope.xml:48`), and this record does not
run it, so the sweep result is expected clean until that gate reports.

Coverage, per mutant:
- `depth > maxDepth` flipped to `>=` → the accepted-bound test
  (`nested(zorphyWireMaxDepth)` must NOT throw) fails.
- the cycle check removed → the three cycle tests fail (no `ArgumentError`).
- the `finally` `path.remove` dropped in the **Iterable** arm → the shared-list
  subtree test fails (a shared list under one parent would be falsely cyclic).
- the `finally` `path.remove` dropped in the **String-keyed map** arm
  (`patch_base.dart:246`) → `a shared String-keyed map is not a cycle and
  still encodes` fails. This test was MISSING at the minted head: the old
  shared-subtree control reused a *list*, so the map cleanups were uncaught —
  removing either map cleanup still left the group green. The two shared-map
  tests added by the #1608 fixes round close that gap.
- the `finally` `path.remove` dropped in the **non-String-keyed map** arm
  (`patch_base.dart:261`) → `a shared non-String-keyed map is not a cycle and
  still encodes` fails (same reason, other arm).
- the error messages → the cycle/depth tests assert the message contains
  `cyclic` / `maxDepth`.
- the nested-patch restart (the #1608 fixes-round change) → `a list holding a
  patch that holds that list throws ArgumentError` fails against the old
  no-argument arm (it recursed to `StackOverflowError`).
- the archetype depth restart → `a bounded archetype nested in a list receives
  the threaded depth` fails against the old no-argument arm (it reported depth
  0 instead of the threaded depth).

## Blast radius (sliced; full suite deferred to the merge gate)

- `dart test -j 2 test/patch_wire/op_decode_test.dart test/patch_values_test.dart
  test/list_patch_delta_test.dart test/set_patch_delta_test.dart
  test/patch_collections_test.dart test/patch_primitives_test.dart`
  → `+114: All tests passed!`
- `dart test -j 2 test/archetype_bases_test.dart
  test/base_interface_signature_discipline_test.dart
  test/legacy_part_compat_test.dart test/patch_base_test.dart`
  → `+31: All tests passed!`
- `bash scripts/check_test_pairing.sh` → OK (baseline clean, shrank-only).
- `sliced: ran the 4a group + patch wire/values/deltas/primitives +
  archetype_bases/interface/legacy compat; full suite deferred to the merge gate`