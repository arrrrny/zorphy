# TDD cycle log — arrrrny/zorphy#1552 (RFC 6901-escape pointer constants in JsonPointerEmitter.pointerConstFields)

**Feature**: fix(#1552) — `JsonPointerEmitter.pointerConstFields` emitted each
field's wireName verbatim as the pointer constant, so a field with
`@ZorphyField(wireName: 'a/b')` or `'c~d'` emitted a colliding unescaped
constant and broke the RFC 6901 round-trip through `resolvePath`.

**Scope**: `zorphy/lib/src/emission/json_pointer_emitter.dart` (single
constant-emission site) + its mirrored
`zorphy/test/emission/json_pointer_emitter_test.dart`. Out of scope: every
other emitter, the patch member stage (already escapes via
`ZorphyPatchWire.pointerToken`), and code outside `json_pointer_emitter`.

## What changed and why

`pointerConstFields` built the constant as `'/${wireName}'` with no escaping.
RFC 6901 requires `~` → `~0` and then `/` → `~1` (in that order) inside a
pointer token, so a wireName containing either could emit a constant that
collided with a nested-pointer segment and never resolved. The PR adds
`_escapePointerToken` and applies it at the single constant-emission site;
`resolvePathMethods` keys its switch arms and lens `path:` off the same
constants, so the resolver stays coupled to the escaped value.

## **RED evidence** (pre-fix emitter — commit `7a7f776b`, before the fix in `1f9d3af2`)

Restored the pre-fix emitter, kept the new tests, ran them:

```
$ cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart --name "1552"
00:00 +0 -1: pointerConstFields RFC-6901-escapes wireNames with / and ~ (#1552)
  Expected: contains '/a~1b'
   Actual:   '/a/b'            (wireName 'a/b' emitted verbatim)
00:00 +0 -2: resolvePath round-trips escaped pointers via the same constants (#1552)
  Expected: not null
   Actual:   <null>
  escaped constant missing:
    static const String slashPointer = '/a/b';   // unescaped — the arm/lens key is the
                                                 // unescaped constant, so '/a~1b' never matches
00:00 +0 -2: Some tests failed.
```

Both new tests fail on the pre-fix emitter: the unescaped `'/a/b'` constant
collides with the nested-pointer segment `/a/b`, and the resolver's arm key is
the unescaped constant, so an escaped pointer never matches.

```
→ 0/2: Some tests failed.
```

## **GREEN evidence** (post-fix — commit `1f9d3af2`)

```
$ cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart --name "1552"
00:00 +2: All tests passed!

$ cd zorphy && dart test -j 2 test/emission/json_pointer_emitter_test.dart   # full file
00:00 +8: All tests passed!

$ cd zorphy && dart analyze --fatal-warnings \
    lib/src/emission/json_pointer_emitter.dart test/emission/json_pointer_emitter_test.dart
No issues found!
```

The fix emits `'/a~1b'` for wireName `a/b` and `'/c~0d'` for `c~d` (escape
order `~`→`~0` then `/`→`~1`, per RFC 6901), an unescaped field name is
emitted unchanged (`'/plain'`), and the resolver couples to the escaped
constant (arm key and lens path are the same constant, so `/a~1b` round-trips).

## Verification scope

Ran only the finding-named test file and its mirrors plus package-wide analyze
on the touched paths — per forklift #1184 the full suite is deferred to the
merge gate. No caller-grep owed: the change is local to the constant emitter
and its own test; `resolvePathMethods` and the patch member stage were checked
as siblings and already consume/escape consistently (patch member escapes via
`ZorphyPatchWire.pointerToken`).