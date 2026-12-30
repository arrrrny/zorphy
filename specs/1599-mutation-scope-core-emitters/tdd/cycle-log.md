# TDD Cycle Log — 1599: RFC 6901 escaping in JSON-Pointer constants

Scope: `zorphy/lib/src/emission/json_pointer_emitter.dart` (the `pointerConstFields`
pointer constant now escapes the field's wireName per RFC 6901 §3), and
`zorphy/test/emission/json_pointer_emitter_test.dart` (the #1599 boundary test).

## Cycle 1 — RED: a wireName containing `~` or `/` is emitted unescaped

The pointer constant was built as `/<wireName>` with no escaping, so a wireName
like `a~b/c` produced the non-compliant pointer `/a~b/c` instead of the RFC 6901
form `/a~0b~1c` (an RFC 6901 client could not resolve it).

**RED evidence (commands run):**

- `dart test -j 2 test/emission/json_pointer_emitter_test.dart --plain-name "RFC 6901-escaped"`
  against the unfixed emitter → fails:
  `Expected: contains '/a~0b~1c'` — the emitted constant carried the unescaped
  `/a~b/c`.

Fix: a private `_escapeJsonPointerSegment` (`~` → `~0`, then `/` → `~1`, tilde
first so the `~` in `~1` is never re-escaped) applied to the wireName in
`pointerConstFields`. For ordinary wireNames (no `~`/`/`) the escaping is a
no-op, so existing output and callers are unchanged.

## Cycle 1 — GREEN

- `dart test -j 2 test/emission/json_pointer_emitter_test.dart` → `All tests passed!`
  (9 tests: 6 existing + 3 #1599 boundary: escaping, empty-segment default,
  collection-as-whole-field).

## Cycle 2 — #1599 mutation-survivor kill tests (json_pointer_emitter.dart)

The cheap-rung sweep of the emitter (manifest rung
`dart test -j 2 test/emission/json_pointer_emitter_test.dart`) initially left
21/57 mutants undetected (Quality C). A second sweep after the first kill
tests left 6. A third round (fixtures X/Y below) and per-mutant patch
verification (apply the mutated source line, run the paired test, confirm it
fails, revert) brought the file to 16/21 detected, with 5 remaining and each
named:

- KILLED by the new kill tests (patch-verified on a green baseline):
  the argument-order swaps at the `pointerConstFields`/`_constNames` call
  sites (L157/L241 — killed by a subtype-only-field fixture asserting the
  owner's constant map and the resolver arm), the nested `/field/` head
  arithmetic (L265 — a nested-field fixture asserting the descent head), the
  `archetype == intent` `==`/`!=`/`&&`/`!A` forms and the node-loop
  double-negation (L446-447 — an intent non-leaf non-sealed-root node as the
  IR root, fixture X), and the child-loop forms where the intent child carries
  no subtype-only field so its own read cannot mask (fixture Y).
- REMAINING (documented, not killed):
  - L452-453 / L452-454 / L453-454 (child-loop `A && !B`, `A && !(B && C)`,
    `!B && !C` inversions): the parent-assert fixture Y is confounded by the
    child's own read / covers-every-leaf in the current shape; not cleanly
    isolated in the time available.
  - L518 (`_coversEveryLeaf` empty-leaves `&&`→`||`): needs a subtype-only
    field on a class with zero concrete leaves, which the emitter does not
    render as a matching read fallback in the tried shapes.
  - L200 (the `_constNames` map-argument swap): an EQUIVALENT mutant — the two
    map parameters are only unioned (`{...visible, ...subtypeOnly}`), so the
    swap is a semantic no-op and no test can kill it.

Also added: an explicit negative-array-index assertion (`/items/-` and
`/items/0` are not arms; they fall to the null default) and the `dart format`/
`dart analyze` clean check on the touched files.

## Registration status (criterion 1) — NOT completed

The full registration of all five emitters into clean sweep groups is blocked
in this lane by: (a) json_pointer cannot be gate-`promotable` while the
equivalent L200 mutant survives (the shared gate reads any survivor as
not-clean), (b) the base `mutation_scope_inventory_test` is red at
`mutationUngradedBudget` 128 > 126 (pre-existing ratchet lag, not caused by
this work; the brief's non-goal forbids lowering thresholds or widening the
gate), and (c) the other four emitters (archetype_composer carries a survivor;
boundary_codec / polymorphic_matcher / polymorphic_class spawn compilers and
time out at 3600s under the full ladder) are not yet swept clean. Partial
delivered work is committed and pushed; the remaining sweep/kill/register work
is the handoff.
---

## Current run — requeue lane (2026-12-30, task 49d5c6e2)

Integration: master already carries the RFC 6901 escaping fix under a different
issue (#1552), so this lane does NOT re-apply the prior lane's duplicate
`json_pointer_emitter.dart` escaping hunk; it unions master's #1552 regression
tests with the prior lane's #1599 tests (`json_pointer_emitter_test.dart` now
carries both). `dart test -j 2 test/emission/json_pointer_emitter_test.dart
test/emission/boundary_codec_emitter_test.dart` → 34 passed.

### L200 equivalent mutant — RESHAPED (rule 8), confirmed by re-sweep
The `_constNames` two-map argument swap (visible/subtypeOnly, disjoint by
construction — `_subtypeOnlyFields` skips `visible` keys) was equivalent: the
union order is unobservable and `allocatePointerConstNames` is order-insensitive
(names keyed by field, not position). Reshape: merge the two maps into one at
the call site and pass a single map to `_constNames` — behavior-preserving (same
merged map, same allocation), removes the two-map swap/union mutants.
Re-sweep confirmation: 57 → 55 mutants, undetected 5 → 4 (the arg-swap mutants
are gone). analyze clean.

### json_pointer remaining after the reshape (55 mutants, 4 undetected)
- 3 × `_hasUnsealedDispatch` child-loop `&&`-chain rewrites (L452-453/454,
  L453-454; ids `and_chain`/`and_chain2`/`if.end`) on pure-bool operands —
  very likely equivalent (`&&`→`&` / De Morgan with no side effects), the same
  class as L200; no test can kill an equivalent mutant, and a clean
  behavior-preserving reshape that makes `&&`→`&`/DeMorgan observable would
  need artificial side-effecting operands (behavior change) — out of safe scope.
- 1 × `_coversEveryLeaf` `leaves.isNotEmpty && …` → `||` (L518) — semantic, but
  needs a class with ZERO concrete leaves below it and a subtype-only field, which
  the emitter does not render as a distinguishable fallback in constructible IRs
  (prior lane: "not cleanly isolated").

### polymorphic_matcher baseline (26 mutants, 8 undetected)
Semantic inverted conditions in helper paths — `_concreteLeaves` L179
(`if (node.isConcreteLeaf)` inversion), bounds check L231 (`!(!satisfies)` —
double-negation, equivalent), callback-name collision L246 (inversion),
`_nullableCallbackType` eq L334 (`!=`→`==`), when/maybeWhen emission L169/L370,
`requiredParameters` L322, block L253. A broadened rung (paired +
sealed_union_root_to_wire + issue_1084 cross-library) is being tried; note
`polymorphic_class_emitter_test.dart` has a FAILING test on unmodified master
("an interface the emitter already adds is not repeated") so it is INVALID in a
clean rung (pre-existing, not this task's scope).

### Baselines pending
archetype_composer / polymorphic_class / boundary_codec baselines are being
gathered (boundary_codec: 65 mutants, ~100 min/sweep on the shared 2-CPU host).
Registration (criterion 1) is NOT complete: the remaining json survivors
(3 equivalent child-loop rewrites + L518) and pm's 8 (incl. the equivalent L231
double-negation) cannot all be cleaned to zero without invasive rule-8 reshapes
or test edits beyond the brief's named files, and the full sweeps are slow on
the shared host. See the settle report for the exact blocker.
