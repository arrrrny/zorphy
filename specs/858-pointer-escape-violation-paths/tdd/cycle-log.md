# Cycle log — #858 pointer-escape a `requireMember` violation path

`ZorphyPatchWire.requireMember(map, key, path, violations)` reports a missing
member at `'<path>/<key>'`. `key` is a JSON Pointer token, so it must be escaped
the way every other path segment in `patch_wire.dart` already is: `~` → `~0`
and `/` → `~1`. Unescaped, a field named `a/b` produced the path `/scores/a/b`,
which reads as a two-token pointer into a nested map — a violation that names a
location that does not exist.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy_annotation && dart test test/patch_wire_review_fixes_test.dart`
  → `00:00 +10 -1: Some tests failed.` against the pre-fix
  `ZorphyPatchWire.requireMember` (the source reverted to `origin/master`,
  `path: '$path/$key'`); excerpt:
  - `a missing member key is pointer-escaped in the violation path` —
    `Expected: ['/scores/a~1b', '/scores/a~0b'] Actual:
    MappedListIterable<FieldViolation, String>:['/scores/a/b', '/scores/a~b']`,
    `Which: at location [0] is '/scores/a/b' instead of '/scores/a~1b'`.

The test is the new one added in this PR (`test/patch_wire_review_fixes_test.dart`,
`a missing member key is pointer-escaped in the violation path`); it fails on the
unfixed source and passes once the path is built from `pointerToken(key)`.

**GREEN evidence:**

- `cd zorphy_annotation && dart test test/patch_wire_review_fixes_test.dart`
  → `00:00 +11: All tests passed!` with the fix in place.
- The existing helper-contract test pins `pointerToken` directly (`a/b` →
  `a~1b`, `a~b` → `a~0b`), and existing path producers already escape `/`
  (`/a~1b` in the patch primitives and enterprise wire tests); no existing path
  test covered `~` in a member key, which the new `requireMember` path test
  (`/scores/a~0b`) now does. This change makes `requireMember` agree with the
  shared helper instead of inventing a second spelling.
