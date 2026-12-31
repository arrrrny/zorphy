# TDD Test List — 1568: an unclosed generic is not canonical; part URIs/paths normalize

Issue: arrrrny/zorphy#1568 (oracle finding G21). `hasCanonicalJsonForm('List<int')`
returned `true` — it tested `open >= 0` without requiring a closing `>` — so
`validator.dart` rejected normalized part directives (`part './foo.zorphy.dart';`
and Windows separators) because it compared the raw URI and split `_basename` on
`/` only.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
| --- | --- | --- | --- |
| 1 | `hasCanonicalJsonForm('List<int')` returns `false` — an unclosed generic has no canonical JSON form | `zorphy/test/canonical_json_test.dart` (pin: `an unclosed generic has no canonical JSON form (#1568)`; shared body `zorphy/test/support/canonical_json_test_suite.dart`) | green |
| 2 | `validator.dart` accepts `part './foo.zorphy.dart';` (leading `./` normalized) | `zorphy/test/validator_test.dart` (pin: `a part directive with a leading ./ prefix is accepted (#1568)`) | green |
| 3 | a Windows `filePath` resolves its basename | `zorphy/test/validator_test.dart` (pin: `a Windows filePath resolves its basename (#1568)`) | green |
| 4 | a part URI with a Windows separator is accepted | `zorphy/test/validator_test.dart` (pin: `a part URI with a Windows separator is accepted (#1568)`) | green |
| 5 | a mismatched part directive is still reported — normalization accepts equivalents, never suppresses a real mismatch | `zorphy/test/validator_test.dart` (`a mismatched part directive does not satisfy the check`, pre-existing) | green |

## Not covered by a test, and why

The Windows-only CI job is `inconclusive: platform` — this host is Linux and the
Windows behavior is unit-verified with synthetic Windows paths (rows 3–4). No
source path is uncovered: the fix touches `zorphy/lib/src/canonical_json.dart`
and `zorphy/lib/validator.dart`, both paired with their mirrored tests above.
