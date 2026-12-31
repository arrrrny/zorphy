---
feature: 1692-typed-codebuilder-emission
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 1
suite_baseline: green
---
# Test List — 1692: convert raw `Code(...)` residuals to typed `code_builder` AST

Backfilled brownfield (issue #392, scope B). The increment converts the
convertible raw `Code(` residuals in the named emission files to typed
`code_builder` 4.13.0 nodes and keeps the emitted output byte-identical (the
boundary/descriptor goldens are the oracle). Irreducible sites (runtime
interpolated strings, String-seam/helper contracts, `Parameter.defaultTo`,
formatting-drift blocks) stay and are named per file in
`zorphy/test/emission/raw_code_conversion_guard_test.dart`. The cycle evidence
is in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | Convertible raw `Code(` residuals convert to typed AST with byte-identical output | SC-1 | example | DONE | `test/emission/raw_code_conversion_guard_test.dart` |
| A2 | The irreducible-site ratchet does not regress | SC-2 | example | DONE | `test/emission/raw_code_ratchet_test.dart` |

## Inner loop: unit behaviors

### `zorphy/lib/src/emission/**`

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U1 | Each convertible residual emits source identical to its typed-AST replacement | FR-1 | example | DONE | paired per-file `*_test.dart` |
| U2 | Irreducible residual count matches the guard, per file | FR-2 | example | DONE | `test/emission/raw_code_conversion_guard_test.dart` |

## Verification commands

- `dart test test/emission/raw_code_conversion_guard_test.dart test/emission/raw_code_ratchet_test.dart`
- Full suite is the merge gate's job (`scripts/local_ci.sh`), not one agent command.

## Out of scope

- Removing irreducible String-seam/helper-contract residuals (named per file in
  the conversion guard).