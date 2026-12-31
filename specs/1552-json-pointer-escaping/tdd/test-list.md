# TDD Test List — 1552: RFC 6901-escape pointer constants in `JsonPointerEmitter.pointerConstFields`

Feature: `JsonPointerEmitter.pointerConstFields` emitted each field's wireName
verbatim as the pointer constant, so a field with `@ZorphyField(wireName:
'a/b')` or `'c~d'` emitted a colliding unescaped constant and broke the RFC 6901
round-trip through `resolvePath` (#1552). Fix: escape at the single
constant-emission site.

RED evidence: `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A field with wireName containing `/` or `~` emits an RFC 6901-escaped pointer constant | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |
| 2 | The escaped constant round-trips through `resolvePath` | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |
| 3 | Ordinary wireNames still emit unescaped (no regression for the common case) | `zorphy/test/emission/json_pointer_emitter_test.dart` | DONE |

## Not covered by a test, and why

- None — the escaping contract is asserted by the paired emitter suite.