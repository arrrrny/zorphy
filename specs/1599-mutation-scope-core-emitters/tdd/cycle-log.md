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
## Finalization — requeue lane 49d5c6e2 (2026-12-31T00:07:54Z heartbeat)

This lane re-verified the brief-named tests on master's emitter and finalized the branch scope:

- Re-ran the two brief-named criterion files on master's `json_pointer_emitter.dart` (after reverting the prior lane's out-of-scope L200 reshape): `dart test -j 2 test/emission/json_pointer_emitter_test.dart test/emission/boundary_codec_emitter_test.dart -j 2` → `All tests passed!` (34/34). Criteria 2 (json_pointer RFC 6901 ~0/~1, empty-key segments, negative array indices) and 3 (boundary_codec nullable enum / DateTime / BigInt / custom converter round-trips) are DELIVERED and green.
- Reverted `29172604`'s L200 reshape in `zorphy/lib/src/emission/json_pointer_emitter.dart` as OUT-OF-SCOPE: the brief names only `zorphy/mutation-scope.xml` and the two test files, and SCOPE forbids "touching files outside the brief's stated blast radius" / refactoring unrelated code. The reshape was behavior-preserving (57→55 mutants, undetected 5→4 by eliminating the equivalent map-argument swap) but did NOT unblock registration (json still has undetected survivors), so it was reverted to keep the branch to the brief-named files. Commit `7e62441e` (Revert). The next lane may re-apply it only if it judges the lib refactor in-scope; the measured effect (57→55 / 5→4) is recorded here so it is not re-derived from scratch.
- Branch scope is now exactly the brief-named files: the two test files (green) + this cycle-log. No lib source refactor, no gate widening.

Criterion 1 (register all 5 emitters into active sweep groups) remains BLOCKED — all five have undetected mutants and the shared gate reads any survivor as not-clean, so no emitter is gate-`promotable`:

- json_pointer_emitter.dart: 57 mutants / 5 undetected (3 child-loop `&&`-chain rewrites in `_hasUnsealedDispatch` L452-454 — likely equivalent `&&`→`&`/DeMorgan on pure bools; L518 `_coversEveryLeaf` empty-leaves `&&`→`||` — semantic, needs a zero-concrete-leaves fixture the emitter does not render; L200 map-argument swap — equivalent, no test can kill it).
- polymorphic_matcher_emitter.dart: 26 mutants / 8 undetected with the paired test; broadened rung (pm paired + sealed_union_root_to_wire + issue_1084 cross-library union mock seed) → 5 undetected, all semantic (inverted conditions L179/L231/L246/L334, removed emissions L169/L253/L322/L370). `polymorphic_class_emitter_test.dart` is red on unmodified master (pre-existing "an interface the emitter already adds is not repeated") — INVALID in a clean rung, must not be used.
- archetype_composer.dart: paired test, 3 undetected (25%) — not cleanly isolated in bounded time.
- polymorphic_class_emitter.dart (52 mutants) and boundary_codec_emitter.dart (65 mutants): TIME-BLOCKED — ~1hr / ~100min per sweep on this 2-CPU, shared-by-4 host; never baselined cleanly (prior lane killed batches left leftover mutants, all reverted).

Per the brief: a partial implementation that closes the issue is a FAILURE, and the non-goal forbids lowering kill-rate thresholds / widening the gate — so NO PR closing #1599 is opened. Settling this task with `errorMessage` (never `cancel`).

Handoff next steps for a lane that can finish: (1) run the broadened rungs (min3-pm_broad2.xml etc. in /var/tmp/sweep-1599-49d5c6e2-...) and per-mutant patch-verification to kill the semantic survivors (esp. pm L231 inverted bounds check — one well-placed fixture may clear it); (2) give polymorphic_class and boundary_codec a full unshared 3600s+ window each to get clean baselines; (3) only register a file when it is genuinely 0-undetected (or survivors proven equivalent), then manifest `<file>`+`<command>` rung, drop it from `mutation-exclusions.txt`, append `zorphy/lib/...` to `mutation-swept.txt`, and set its `mutation-exclusion-probes.txt` row to `promotable <mutants> 0 <seconds>`; (4) run the `mutation_scope_inventory_test` guard and the blast-radius slice before any PR.
