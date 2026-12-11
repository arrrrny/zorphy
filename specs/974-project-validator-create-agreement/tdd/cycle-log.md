# TDD Cycle Log — 974: `zorphy validate` agrees with `zorphy create`

Feature: arrrrny/zorphy#979.
Source: `zorphy/lib/src/cli/services/project_validator.dart`.

## Cycle 1 — RED: the scaffolded-project contract

The behavior suite (`zorphy/test/support/project_validator_test_suite.dart`,
invoked from the mirrored pair `test/cli/services/project_validator_test.dart`
and the sweep's `test/runtime/project_validator_test.dart` home) was written
first and run against the unfixed source (`origin/master`).

**RED evidence (command run, output excerpted):**

```bash
cd zorphy && dart test -j 2 test/runtime/project_validator_test.dart
```

→ `00:02 +54 -22: Some tests failed.`

The 22 failures are exactly the three reported defects, e.g.:

- `part directives and generated files a scaffolded entity with only the .g.dart part and file is clean`
- `pub dependencies accepts zorphy declared in dev_dependencies`
- `pub dependencies a missing zorphy hint carries no forbidden version literal`

## Cycle 2 — GREEN

After the fix (either part spelling, either dependency section, no version
literal in the hints):

```bash
cd zorphy && dart test -j 2 test/runtime/project_validator_test.dart
```

→ `00:01 +76: All tests passed!`

The pre-existing homes stay green too:

```bash
cd zorphy && dart test -j 2 test/validate_test.dart test/cli/services/project_validator_test.dart
```

→ `00:03 +86: All tests passed!`

## Cycle 3 — mutation hardening

`project_validator.dart` left `mutation-sweep-backlog.txt` and joined
`mutation-scope.xml`; `mutationBacklogBudget` dropped 20 → 19 and the measured
mass was added to `mutation-weights.txt`.

The first one-file sweep (same test command the scope runs) left 6 survivors
across 3 spots. Each was closed by a real assertion or a rule-8 reshape:

- `indent <= headerIndent` → tests for a same-indent and a lesser-indent key
  ending a section;
- the principal-key regex classes → keys `#SellerId` (uppercase first letter)
  and `#key1` (digit);
- the generic `catch` in `_checkPubDependencies` → undecodable pubspecs throw
  `FileSystemException` (asserted), and the unreachable generic clause was
  deleted per rule 8;
- a blank-line `result.add(line)` → blank lines are skipped; the joined text
  the key scan reads is identical.

Final sweep:

```bash
cd zorphy && bash ../scripts/mutation_gate.sh \
  --scope <one-file manifest> --run <one-file manifest> --out <out dir>
```

→ `Mutations 121, Undetected 0 (0.00%), Timeouts 0, Not covered by tests 0,
Quality Rating A, Success true`

## Cycle 4 — RED then GREEN: a declared part's file is always required

Review follow-up on PR #982: `hasAnyGenerated` gated both missing-file
findings, so a source declaring BOTH parts with only one file on disk was
reported clean although it cannot compile. The two regression tests
(`a declared part is required even when the sibling file exists`, and its
reverse) were added to the shared suite first and run against the unfixed
source.

**RED evidence:**

```bash
cd zorphy && dart test -j 2 test/runtime/project_validator_test.dart
```

→ `00:00 +76 -2: Some tests failed.` (exactly the two new cases)

**GREEN after threading the declared-part flags into `_checkGeneratedFiles`:**

```bash
cd zorphy && dart test -j 2 test/runtime/project_validator_test.dart test/cli/services/project_validator_test.dart
```

→ `00:00 +156: All tests passed!`

```bash
cd zorphy && dart test -j 2 test/validate_test.dart test/cli/typed_exception_handling_test.dart
```

→ `00:02 +28: All tests passed!`

Two test-only findings rode along: the unreadable-pubspec test now verifies
the read actually fails (and skips under a DAC-bypass process), and the
non-class fixture carries a `$`-prefixed annotated class beside its enum so
the prefix check is genuinely exercised.
