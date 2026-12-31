# TDD Test List — 1552: RFC 6901-escape pointer constants in JsonPointerEmitter

Feature: `JsonPointerEmitter.pointerConstFields` emits RFC 6901-escaped pointer
constants (`~1` → `/1`, `~0` → `~0`), and `resolvePath` round-trips escaped
pointers through those same constants instead of re-deriving them. RED
evidence for each cycle lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/emission/json_pointer_emitter_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | `resolvePath` round-trips escaped pointers via the same constants the emitter emits (#1552) | `resolvePath round-trips escaped pointers via the same constants (#1552)` | COMPLETE |
| 2 | The emitter's generic-hierarchy fallback rows stay consistent with the pointer constants (pruned generic leaf keeps read/write fallbacks; local hierarchy stays exhaustive; covariant narrowing casts each arm) | `a pruned generic leaf keeps the subtype read/write fallbacks`, `a fully local hierarchy with localQualNames stays exhaustive (no fallback)`, `a covariant-narrowed field casts each arm to the leaf declaration` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `json_pointer_emitter.dart`.** The file is graded
  by the merge gate; this PR pins the pointer-constant round-trip, not its
  scope.