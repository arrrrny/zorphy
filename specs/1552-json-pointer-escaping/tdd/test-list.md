# TDD Test List — 1552: RFC 6901-escape pointer constants in JsonPointerEmitter

Feature: `JsonPointerEmitter.pointerConstFields` emits each field's wireName as
an RFC 6901-escaped pointer constant (`~` → `~0`, then `/` → `~1`), so a wire
name containing `/` or `~` no longer collides with a nested-pointer segment
and `resolvePath` round-trips. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `pointerConstFields` escapes wireNames with `/` and `~` per RFC 6901 (`/a~1b`, `/c~0d`) | `zorphy/test/emission/json_pointer_emitter_test.dart` | COMPLETE |
| 2 | `resolvePath` round-trips escaped pointers via the same constants (arm key and lens path share the constant) | `zorphy/test/emission/json_pointer_emitter_test.dart` | COMPLETE |
| 3 | An unescaped/plain field name is emitted unchanged (`/plain`) | `zorphy/test/emission/json_pointer_emitter_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md`: both new tests RED on the pre-fix emitter (`7a7f776b`)
— unescaped `/a/b` collided with the nested segment, `/a~1b` never matched —
and GREEN after the fix (`1f9d3af2`).

## Not in this PR (named, not silently dropped)

- Other emitters / the patch member stage (already escapes via
  `ZorphyPatchWire.pointerToken`) — out of scope per the cycle-log.
- Full-suite run — deferred to the merge gate.