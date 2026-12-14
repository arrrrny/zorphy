---
feature: 1093-intent-descriptor-unused-tag
branch: fix/issue-1093
loop: outside-in
spec_criteria: 2
updated_at: 761cf15c
suite_baseline: red
---
# Test List — the unread `tag` local in a dispatch descriptor

Backfilled from this spec's `tdd/cycle-log.md` after the cycle landed. The
defect is a generated-code shape: `IntentEmitter._dispatchDecodeBody` declared
`final Object? tag = raw['kind'];` on every dispatch descriptor, but the local
is only ever *read* to route a generic leaf — so a plain descriptor emitted an
unused local and `dart analyze --fatal-infos` failed the generated part
(`unused_local_variable`).

Both rows are `DONE` against tests that exist and pass on `761cf15c`; each was
observed RED first (cycle 1 of the log).

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| A1 | A dispatch descriptor with nothing to route declares no `tag` local and falls straight through to `<Root>.fromWire(raw)` | DONE | `test/emission/intent_emitter_test.dart` |
| A2 | A dispatch root that routes a generic leaf still reads the tag, so routing keeps its discriminator | DONE | `test/emission/intent_emitter_test.dart` |

## RED evidence

- `dart test -j 2 test/emission/intent_emitter_test.dart`
  → `a dispatch descriptor with nothing to route declares no tag local (#1093) [E]`
  → `Expected: not contains 'final Object? tag'`
  → `Actual: ... '    final Object? tag = raw[\'kind\'];' ...`

## GREEN evidence

- `dart test test/emission/intent_emitter_test.dart test/emission/intent_descriptor_test.dart test/runtime/intent_descriptor_generic_test.dart`
  → `04:23 +21: All tests passed!`
- `dart format` → 2 files, 0 changed; `dart analyze --fatal-infos` on both files
  → `No issues found!`
