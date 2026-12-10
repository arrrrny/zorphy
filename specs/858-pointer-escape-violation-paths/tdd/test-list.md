# TDD Test List — 858: pointer-escape `requireMember` violation paths

Feature: `ZorphyPatchWire.requireMember` must report a missing member at a JSON
Pointer, so a key containing `~` or `/` is escaped (`~0` / `~1`) the same way
every other path segment in `patch_wire.dart` already is.

Status note: the escaping is **not implemented in this tree yet**.
`requireMember` still appends the raw key
(`zorphy_annotation/lib/src/patch_wire.dart`), and the committed tests exercise
`pointerToken` directly, not `requireMember` with these keys. There is no
committed cycle log for this spec.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | A missing member key containing `/` yields the escaped token `a~1b` in the violation path | `zorphy_annotation/test/patch_wire_review_fixes_test.dart` | pending |
| 2 | A missing member key containing `~` yields the escaped token `a~0b` | `zorphy_annotation/test/patch_wire_review_fixes_test.dart` | pending |
| 3 | An ordinary key still reports `<path>/<key>` unchanged (no over-escaping) | `zorphy_annotation/test/patch_wire_review_fixes_test.dart` | DONE |
| 4 | The `patch_wire` suite stays green, including the sibling paths that already escape | `zorphy_annotation/test/` | DONE |

## Notes

- The escape is shared with the existing path producers; this change makes
  `requireMember` the last producer to agree with them rather than a second
  spelling.
- Rows 1-2 stay `pending` until `requireMember` escapes through `pointerToken`
  and a test calls it with each key.
