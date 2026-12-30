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