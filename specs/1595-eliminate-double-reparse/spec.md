# Spec — #1595: Eliminate double re-parse in `EntityCreator.removeField` & memoize `_visibleFields`

- **Issue**: arrrrny/zorphy#1595 (labels: enhancement, codegen, spec, cli,
  engine-audit, performance, priority:low)
- **Track**: engine | **Severity**: LOW
- **Baseline**: `arrrrny/zorphy` @ `10ef47d82722` (`3.11.8`); implemented on
  `master` (PR branch `feat/issue-1595`).

## Problem

`EntityCreator.removeField` parses the target entity file twice in
succession — once for the source AST, once again for the post-removal text to
recompute the remaining getters — even though the second list is exactly the
first class's getters minus the removed member. `JsonPointerEmitter`'s
`_JsonPointerFields._visibleFields` / `_subtypeOnlyFields` recompute the
visible-field map per call site instead of once per node per emission pass.

Both are pure performance defects: the output is identical today, so they are
invisible to behavioral tests and only show up as wasted parses/recomputations.

## Scope (files named by the issue)

- `zorphy/lib/src/cli/entity_creator.dart` — `removeField` (reuse the single
  parse; drop the redundant re-parse of `withoutMember`).
- `zorphy/lib/src/emission/json_pointer_emitter.dart` (+ its part
  `json_pointer_emitter_internal.dart`, which holds `_JsonPointerFields`) —
  memoize `_visibleFields` per emitter instance.

Out of scope: any behavior change, any other emitter/class, any public API
change. The refactor is output-identical by construction.

## Prescribed implementation

1. `removeField`: compute the remaining getters from the already-parsed target
   class (`_classGetters(target.body)` filtered by the removed member name)
   instead of re-parsing `withoutMember`. The removed member is the getter (or
   multi-variable field) named `fieldName`, so the filtered list equals the
   re-parse's list. `_rewriteImports` still parses the post-removal text, but
   that is the pre-existing import-pruning scan on a different string, not the
   duplicated field-list re-parse.
2. `_JsonPointerFields`: add a per-instance `Map<ZorphyNodeIr, Map<String,
   _Field>>` cache and route `_visibleFields` through it (`putIfAbsent`); the
   IR is immutable for the emitter's lifetime, so a node's map never changes.
   `_subtypeOnlyFields` inherits the memo through its `_visibleFields` calls.

## Acceptance criteria (from the issue, 1:1)

- [ ] `removeField` parses the target file once.
- [ ] `JsonPointerEmitter` computes `_visibleFields(node)` once per node per
      emission pass.

## Verification

- Paired/regression tests: `zorphy/test/cli/
  entity_creator_remove_field_reuse_test.dart` (exact remaining-getter lists,
  multi-variable-field non-getter edge, only-getter→empty, parse-clean output)
  and `zorphy/test/emission/json_pointer_emitter_internal_test.dart` (the
  un-grandfathered pair: inherited-via-`superTypes` visibility and pointer
  consts, subtype-only dispatch — the anti-mask for the memo).
- Both new suites pass on the unmodified base lib (behavior-preserving).
- Line-scoped mutation evidence in `tdd/cycle-log.md` (RED shape 2:
  behaviour-preserving) per `scripts/tdd_artifact_gate.sh`.