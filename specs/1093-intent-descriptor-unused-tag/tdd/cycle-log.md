# TDD Cycle Log — Issue #1093

Append-only evidence for the unused `tag` local in `IntentEmitter`'s dispatch
descriptor (`zorphy/lib/src/emission/intent_emitter.dart`,
`_dispatchDecodeBody`).

## Cycle 1 — RED: a plain dispatch descriptor declared an unread `tag`

**Test-first step.** A paired test in
`zorphy/test/emission/intent_emitter_test.dart` resolves the issue's own
hierarchy (a non-generic sealed root `$AgentSessionIntent` with one
non-generic leaf) and asserts the root descriptor does not declare
`final Object? tag` and falls straight through to
`AgentSessionIntent.fromWire(raw)`. A second test pins the other side: a root
that routes a generic leaf still reads the tag.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart`
  → `00:07 +1 -1: a dispatch descriptor with nothing to route declares no tag local (#1093) [E]`
  → `Expected: not contains 'final Object? tag'`
  → `Actual: ... '    final Object? tag = raw[\'kind\'];' ...`
  → `00:09 +2 -1: Some tests failed.`

## Cycle 2 — GREEN

The dispatch body now collects the generic leaves first and declares the tag
only when it is read: on a generic dispatch node (its error line reports the
expected tags) or when a generic leaf is routed by it. A plain dispatch
descriptor emits only the static-dispatch fallback.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart test/emission/intent_descriptor_test.dart test/runtime/intent_descriptor_generic_test.dart`
  → `01:18 +21: All tests passed!`

## Cycle 3 — the touched slice

- `cd zorphy && dart format lib/src/emission/intent_emitter.dart test/emission/intent_emitter_test.dart`
  → `Formatted 2 files (0 changed) in 0.03 seconds.`
- `cd zorphy && dart analyze --fatal-infos lib/src/emission/intent_emitter.dart test/emission/intent_emitter_test.dart`
  → `No issues found!`

The full suite is deferred to the merge gate (brief §5).
