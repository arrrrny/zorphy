# TDD Test List — 1552: RFC 6901-escaped pointer constants in JsonPointerEmitter

Feature: `JsonPointerEmitter.pointerConstFields` emits each field's wireName
through RFC 6901 escaping, so a field with `@ZorphyField(wireName: 'a/b')` or
`'c~d'` emits a distinct, non-colliding pointer constant and survives a
`resolvePath` round-trip (#1552).

Backfilled from `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `/` in a wireName is emitted as an escaped pointer constant, not a colliding raw one | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |
| 2 | A `~` in a wireName is emitted as the RFC 6901 `~1` escape | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |
| 3 | The emitted constants round-trip through `resolvePath` | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory for the collision and escape cycles.

## Verification commands

- Single test: `dart test -n "<name>" <file>` (from `zorphy`)