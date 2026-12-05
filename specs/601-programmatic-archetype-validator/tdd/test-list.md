# TDD Test List — 601 (PR #604): programmatic `ZorphyArchetypeValidator` (Layer 0)

Feature: Layer 2's Gate 2 must reject an invalid archetype *before* anything is
committed to disk, so it cannot shell out to `build_runner` or `pub` to discover
whether a source is valid. `package:zorphy/validator.dart` is the in-memory
answer: it parses the source with `package:analyzer`'s `parseString` and
inspects the SYNTAX TREE only (no resolver, no disk writes), returning
`ZorphyDiagnostic`s for the four L0 rules. Companion to
`specs/601-programmatic-archetype-validator/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | `ZORPHY_L0_MISSING_DOLLAR_PREFIX`: an archetype class whose name lacks the `$` prefix is flagged | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 2 | A `$`-prefixed archetype class is accepted (no diagnostic) | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 3 | `ZORPHY_L0_MISSING_PART_DIRECTIVE`: a file declaring an archetype but no `part` directive is flagged | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 4 | A file declaring the matching `part` directive is accepted | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 5 | `requirePartDirective: false` suppresses the part check, with and without a `filePath` | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 6 | Validating an archetype without a `filePath` throws (the contract needs the path) | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 7 | `ZORPHY_E004`: an `@ZorphyIntent` field whose type has no canonical JSON form is flagged | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 8 | An `@ZorphyIntent` whose fields are all canonical JSON is accepted | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 9 | Every variable of a multi-variable field declaration is flagged, not just the first | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 10 | `ZORPHY_L0_MISSING_REPLAY_SAFE`: an `@ZorphyIntent` without the required `replaySafe` argument is flagged | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 11 | An `@ZorphyIntent` that passes `replaySafe` is accepted | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 12 | A fully valid archetype source yields no diagnostics | `zorphy/test/validator/archetype_validator_test.dart` | DONE |
| 13 | A source with no archetype yields no diagnostics | `zorphy/test/validator/archetype_validator_test.dart` | DONE |

## Notes

- The library did not exist before this PR, so the contract test IS the RED: it
  imports `package:zorphy/validator.dart` and fails to load against the base
  tree. The cycle-log records that as the failing evidence.
- Rows 1–13 all drive the REAL validator against literal source strings, so
  each rule is pinned at the public `validateSource` boundary rather than
  against an internal helper.
- Every row carries a paired accept case (rows 2, 4, 8, 11, 12, 13), so a rule
  cannot be "fixed" by flagging everything — the negative cases would fail.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.
