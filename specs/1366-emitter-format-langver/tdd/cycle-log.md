# Cycle log — #1366 emitter still joins long `expected:` vs Dart 3.14 `dart format` (ui_node.zorphy.dart)

Bug: arrrrny/zorphy#1366. Regenerating `packages/zuraffa_ast/lib/src/ast/ui_node.zorphy.dart`
with zorphy 3.11.5 emits the long union `expected: 'String (one of: …)'` literals
JOINED on one line, but the repo gate runs `dart format` at the file's language
version (3.11 for zuraffa_ast) and SPLITS them, so regeneration is dirty and
`dart format --output=none --set-exit-if-changed` exits 1 (3 hunks, lines ~537/2062/7682).

## Root cause (pinned)

The shared-part builder floored the formatter to `max(consumer, 3.13)` (#1358).
pub `dart_style 3.1.14` at **3.13 JOINS** long `expected:` literals, but the
gate at the consumer's **3.11** language version **SPLITS** them — so the 3.13
floor made 3.11 consumers emit joined text the 3.11 gate rewrites. The #1358
write-up's premise (that 3.11 collapsed these) did not hold: at 3.11
`dart_style 3.1.14` splits them and matches the gate. Measured matrix (pub
`dart_style 3.1.14`, and the real SDK 3.14.0 `dart format` at langver 3.11):

| string | 3.11 | 3.12 | 3.13 | 3.14 |
|---|---|---|---|---|
| 6-tag `expected:` | split | split | join | join |
| 24-tag `expected:` | split | split | join | join |

The real committed `ui_node.zorphy.dart` is dirty at 3.11 for exactly this (3
joined `expected:` hunks) plus `List.unmodifiable` hunks; the 3.11 gate wants
them split. Fix: format at the **consumer's language version** (remove the 3.13
floor) — for 3.13+ consumers the floor was a no-op, so only <3.13 consumers
change, and they now get their gate-canonical form.

## **RED evidence** (commands run):

On the unfixed builder (3.13 floor), the new regression test
`zorphy/test/emission/issue_1366_emitter_format_test.dart` fails — a 3.11
consumer gets the joined form, not the gate-clean split:

```
$ dart test -j 2 test/emission/issue_1366_emitter_format_test.dart
→ 00:08 +0 -1: Some tests failed.

Expected: contains 'expected:\n'
Actual: '... expected: 'String (one of: zfa_column_node, zfa_row_node, ...)''   (joined on one line)
Which: long expected: literal was joined on one line (the #1366 bug: builder formatted the 3.11 consumer at 3.13)
```

And the real gate on the emitted part (real SDK 3.14.0 `dart format` at langver
3.11, in a temp 3.11 package) exits 1 (dirty) on that joined output.

## Cycle — GREEN (the fix):

`zorphy/lib/src/shared_part_builder_emission.dart`: `canonicalFormatVersion`
now returns the consumer's language version (no 3.13 floor); stale doc comments
updated. The three tests that pinned the floor are corrected to the gate-aligned
behavior (they asserted the buggy 3.13 join):

- `zorphy/test/shared_part_builder_emission_test.dart` — `canonicalFormatVersion`
  pins: 3.11→3.11, 3.12→3.12 (were 3.13); 3.13/3.14/4.0/null unchanged.
- `zorphy/test/emission/shared_part_builder_format_test.dart` (#1232) — asserts
  the 3.11 consumer gets the 3.11 fixed point and not the 3.13 join.
- `zorphy/test/emission/issue_1358_emitter_format_test.dart` (#1358) — asserts
  the 3.11 consumer gets the 3.11-canonical split, not the 3.13 join.

```
$ dart test -j 2 test/emission/issue_1366_emitter_format_test.dart \
      test/emission/issue_1358_emitter_format_test.dart \
      test/emission/shared_part_builder_format_test.dart \
      test/shared_part_builder_emission_test.dart
00:39 +11: All tests passed!

$ dart test -j 2 test/shared_part_builder_test.dart \
      test/shared_part_builder_emission_test.dart \
      test/emission/shared_part_builder_format_test.dart \
      test/emission/issue_1358_emitter_format_test.dart \
      test/emission/issue_1366_emitter_format_test.dart
01:58 +39: All tests passed!

$ dart analyze lib/src/shared_part_builder_emission.dart \
      test/emission/issue_1366_emitter_format_test.dart \
      test/emission/issue_1358_emitter_format_test.dart \
      test/emission/shared_part_builder_format_test.dart \
      test/shared_part_builder_emission_test.dart
No issues found!
```

The #1366 test also asserts the real SDK 3.14.0 `dart format` at langver 3.11
reports the emitted part clean (exit 0) — green after the fix, red (exit 1) on
the unfixed 3.13-floor builder.

## E2E (regenerate the real `zuraffa_ast` part)

Path-overrode the zuraffa_ui workspace (`dependency_overrides` → this patched
monorepo), `rm -rf packages/zuraffa_ast/.dart_tool`, re-`pub get`, and ran
`dart run build_runner build` in `packages/zuraffa_ast` with the patched zorro.
Result on the regenerated `lib/src/ast/ui_node.zorphy.dart`:

- the 3 union `expected: 'String (one of: …)'` literals are now **SPLIT**
  (`expected:` on its own line; 3 split / 0 joined) — the #1366 fix applied to
  the real 24/10/12-tag unions;
- the regenerated file is byte-identical to HEAD (`git diff` empty) — HEAD
  already carried the split expected — and the 3.11 gate still exits 1 on
  `List.unmodifiable(...)` formatting, which is ALSO dirty in HEAD
  (pre-existing): a pub `dart_style 3.1.14`@3.11 vs gate-@3.11 divergence on
  that separate construct, flagged as a separate residual in the #1358
  cycle-log — not the #1366 expected lines. The #1366 unit test
  (`issue_1366_emitter_format_test.dart`, real SDK gate at langver 3.11) is
  red on the unfixed builder and green with this fix.

(Temporary E2E override reverted after the run; it was in the scratch
zuraffa_ui clone only.)

## Note on the corrected pinning tests

The #1358 and #1232 tests asserted the 3.13 floor, which is the #1366
regression. They are updated to assert the correct gate-aligned behavior (3.11
consumer → 3.11-canonical split). These are fixes to tests encoding the bug,
not weakened gates: the new assertions require the output to be the consumer's
canonical (split) form that the real 3.11 gate accepts.