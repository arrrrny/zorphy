# TDD Cycle Log — 601: programmatic `ZorphyArchetypeValidator` (Layer 0)

Scope: `zorphy/lib/validator.dart`,
`zorphy/test/validator/archetype_validator_test.dart`.

Layer 2's Gate 2 must reject an invalid archetype *before* anything is committed
to disk, so it cannot shell out to `build_runner` or `pub` to find out whether a
source is valid. `package:zorphy/validator.dart` is the in-memory answer: it
parses the source with `package:analyzer`'s `parseString` and inspects the syntax
tree only, returning `ZorphyDiagnostic`s for the four L0 rules (missing `$`
prefix, missing `part` directive, `ZORPHY_E004` non-encodable `@ZorphyIntent`
field, missing `replaySafe`).

The library did not exist before this PR, so the contract test is the RED: it
imports `package:zorphy/validator.dart` and every rule it pins is unavailable.

## Cycle 1 — RED: the validator library does not exist

The new behavioral test
`test/validator/archetype_validator_test.dart` encodes the contract for all four
diagnostics plus the clean-source case. Run against the base (unfixed) tree,
where `zorphy/lib/validator.dart` is absent, the suite cannot load —
`ZorphyArchetypeValidator` is not defined anywhere in the package.

**RED evidence (command run, output excerpted):**

```bash
dart test test/validator/archetype_validator_test.dart
```

  → `00:00 +0 -1: Some tests failed.` against the base (unfixed) tree — the
validator library is missing, so none of the four L0 rules can be evaluated:

```text
00:00 +0: loading test/validator/archetype_validator_test.dart
00:00 +0 -1: loading test/validator/archetype_validator_test.dart [E]
  Failed to load "test/validator/archetype_validator_test.dart":
  test/validator/archetype_validator_test.dart:5:8: Error: Error when reading 'lib/validator.dart': No such file or directory
  import 'package:zorphy/validator.dart';
         ^
  test/validator/archetype_validator_test.dart:13:25: Error: Method not found: 'ZorphyArchetypeValidator'.
        const validator = ZorphyArchetypeValidator();
                            ^^^^^^^^^^^^^^^^^^^^^^^^

00:00 +0 -1: Some tests failed.

Failing tests:
  test/validator/archetype_validator_test.dart: loading test/validator/archetype_validator_test.dart
```

## GREEN: all four L0 diagnostics are emitted, clean source stays silent

After adding `zorphy/lib/validator.dart` (syntax-tree walk, no analyzer
resolution, no disk writes), the same command passes — 11 tests covering the
`ZORPHY_L0_MISSING_DOLLAR_PREFIX`, `ZORPHY_L0_MISSING_PART_DIRECTIVE`,
`ZORPHY_E004` and `ZORPHY_L0_MISSING_REPLAY_SAFE` diagnostics, their accept
cases, the `requirePartDirective: false` escape hatch, and two clean-source
no-diagnostic cases:

**GREEN evidence:**

```bash
dart test test/validator/archetype_validator_test.dart
```

  → `00:00 +11: All tests passed!`

The full suite, `dart analyze --fatal-infos` and the analyzer-14 leg are
certified by the merge gate.
