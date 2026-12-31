---
feature: 1552-json-pointer-escaping
branch: fix/issue-1552
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: 2bfaaddd
updated_at: 2bfaaddd
suite_baseline: green
---
# Test List — 1552: RFC 6901-escape pointer constants in JsonPointerEmitter.pointerConstFields

Backfilled from `tdd/cycle-log.md` (issue #1552). `pointerConstFields`
emitted each field's wireName verbatim as the pointer constant, so a field
with `@ZorphyField(wireName: 'a/b')` or `'c~d'` emitted a colliding
unescaped constant and broke the RFC 6901 round-trip through `resolvePath`.
Fix: `_escapePointerToken` (`~` → `~0` then `/` → `~1`) applied at the single
constant-emission site; the resolver keys its arms/lenses off the same
constants.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | `pointerConstFields` RFC-6901-escapes wireNames with `/` and `~` (emits `/a~1b` for wireName `a/b`) | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |
| 2 | `resolvePath` round-trips escaped pointers via the same constants (the escaped arm key matches) | DONE | `zorphy/test/emission/json_pointer_emitter_test.dart` |

## Evidence

- `cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart --name "1552"` → 2 red on the pre-fix emitter (`Expected: contains '/a~1b' Actual: '/a/b'`), 2 passed on the fix; full file `+8: All tests passed!`.
- `dart analyze --fatal-warnings` clean on the touched source + test.