# TDD Cycle Log — Issue #1503 (generic entity declarations, `class $Foo<T>`)

Append-only evidence for generic entity emission in
`zorphy/lib/src/cli/models/entity_config.dart`,
`zorphy/lib/src/cli/generators/entity_template_generator.dart` and the
`zorphy create` CLI (`zorphy/lib/src/cli/commands/entity_commands.dart`).

## Cycle 1 — RED: generic scaffolds did not emit type parameters

**Test-first step.** Added, failing first, in
`zorphy/test/cli/generators/entity_template_generator_test.dart` and
`zorphy/test/cli/commands/entity_commands_test.dart` (plus the new pair
`zorphy/test/cli/models/entity_config_test.dart`): a generic root must emit
`class $Box<T>` and `T get value;`; a generic union root must declare `<T>` on
the root and each variant and implement `$Shape<T>`; a generic subtype must
declare the inherited parameter and implement `$Box<T>`; an inline subtype of a
generic sealed root must do the same; and `zorphy create --type-param T` must
emit the generic declaration.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/cli/commands/entity_commands_test.dart`
  → `00:01 +90 -6: Some tests failed.`
  → `generic entity declarations (issue #1503) a generic root entity emits its type parameters and parses [E]`
    `Expected: contains 'class $Box<T>'` / `Actual: ... 'abstract class $Todo {' ...` / `Which: does not contain 'class $Box<T>'`
  → the same failure for the union root (`class $Shape<T>`), the subtype
    (`class $Wrapper<T>` / `implements $Box<T>`), the inline subtype
    (`class $Square<T>` / `implements $Shape<T>`), and the CLI test
    (`a --type-param reaches the generated generic declaration`).

## Cycle 2 — GREEN

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/cli/commands/entity_commands_test.dart`
  → `00:01 +95 -1: Some tests failed.` — the single failure is the pre-existing
    `the create help keeps its hyphenated flags and phrases` test, red at clean
    HEAD (verified by stashing the change; it asserts `contains('type-safe')`,
    a string never present in the help text) and unrelated to generics.
- Default-output unchanged: the generator's pre-change output for a plain
  entity / value object / union, diffed against the post-change output, is
  byte-for-byte identical.
- `cd zorphy && dart analyze lib/src/cli/models/entity_config.dart lib/src/cli/commands/entity_commands.dart lib/src/cli/generators/entity_template_generator.dart`
  → `No issues found!`
- `cd zorphy && dart format <the five touched paths>` → clean.

## Cycle 3 — pairing + tdd artifact gates

- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
  → OK: `entity_config.dart` is un-grandfathered with its new mirror test
    (`zorphy/test/cli/models/entity_config_test.dart`) and the baseline entry
    is removed (baseline only shrinks).
- `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD`
  → pass: this cycle-log carries the RED record (marker + failing command +
    failure output) added in this PR.

## Cycle 4 — API golden + pairing baseline + gates

- `cd zorphy && ./tool/api_summary_regenerate.sh`; the committed `api.txt`
  matches the regenerated public API: `dart test test/api/api_summary_golden_test.dart`
  → `+3: All tests passed!`. The regeneration adds the new
  `EntityConfig.typeParams` constructor/getter/copyWith member and drops two
  `VersionChecker` members (`maxResponseBytes`, `tryParseVersion`, both in
  `version_checker_internal.dart`, not public API) that appeared only in the
  prior stale golden — pre-existing golden drift corrected by the authoritative
  regeneration, required for the gate to pass.
- `bash scripts/check_test_pairing.sh --base origin/master --head HEAD`
  → OK. Also removed two pre-existing stale baseline entries
  (`entity_template_spec_a/b.dart` — files that never existed at master; renamed
  in the #1463 split, baseline not updated) so the baseline is clean and
  shrink-only. `entity_config.dart` was un-grandfathered with its new mirror
  test (`zorphy/test/cli/models/entity_config_test.dart`).
- `dart test -j 2 test/cli/build_contract_test.dart` alone → `+4: All tests
  passed!` (an earlier full-suite run showed its JIT-compile test red under
  host load — the test documents that sensitivity; it is not this change).

The full zorphy suite result is recorded in the PR body (brief §5/§7).