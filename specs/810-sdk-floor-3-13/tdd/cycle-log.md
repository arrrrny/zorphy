# TDD Cycle Log — 810: raise the zorphy family SDK floor to 3.13

Scope: `zorphy/pubspec.yaml`, `zorphy_annotation/pubspec.yaml`,
`zorphy_migrator/pubspec.yaml` (`environment.sdk`), the version-locked `3.1.0`
bump that carries the floor, and the `zorphy/test/release/` pins that read them.
The floor is pinned by `zorphy/test/release/sdk_floor_alignment_test.dart`
(issue #351); the released artifacts are pinned by
`zorphy/test/release/release_artifacts_test.dart` and
`zorphy/test/release/dependency_constraints_unchanged_test.dart`.

## What changes, and what does not

The behaviour under change is the package's declared language floor:
`>=3.12.0` becomes `>=3.13.0` in all three version-locked packages. A `3.12.x`
consumer must no longer resolve; a `3.13.0` consumer must.

The `zorphy/lib/**` diff in this PR is **not** a behaviour change. It is the
Dart 3.13 "tall style" formatter reflow of nine files, produced by the very
formatter the raised floor selects. No token, control-flow path or public
signature changes: the whole diff is argument-list and cascade line breaking
(e.g. `MergeStrategy`: a `.where(...).toList()` chain re-wrapped; `version_checker`:
two `typedef` function types re-flowed). The gate that pins it is the CI `format`
job (`dart format --output=none --set-exit-if-changed .`, issue #327).

## Cycle 1 — RED: the 3.13 assertions reject the 3.12 floor

`zorphy/test/release/sdk_floor_alignment_test.dart` was updated first, then run
against the pre-PR pubspecs (floors reverted to `>=3.12.0`). The floor still
admits `3.12.0`, so both package legs fail.

**RED evidence (command run, output excerpted):**

```bash
dart test test/release/sdk_floor_alignment_test.dart
```

  → `00:00 +1 -2: Some tests failed.` against the `>=3.12.0` pubspecs:

```text
00:00 +0 -1: SDK floor alignment (2.5.0) zorphy declares an SDK floor of >=3.13.0 [E]
  Expected: false
    Actual: <true>

  package:matcher                                  expect
  test/release/sdk_floor_alignment_test.dart 33:7  main.<fn>.<fn>

00:00 +0 -2: SDK floor alignment (2.5.0) zorphy_migrator declares an SDK floor of >=3.13.0 [E]
  Expected: false
    Actual: <true>

  package:matcher                                  expect
  test/release/sdk_floor_alignment_test.dart 40:7  main.<fn>.<fn>

00:00 +1 -2: Some tests failed.

Failing tests:
  test/release/sdk_floor_alignment_test.dart: SDK floor alignment (2.5.0) zorphy declares an SDK floor of >=3.13.0
  test/release/sdk_floor_alignment_test.dart: SDK floor alignment (2.5.0) zorphy_migrator declares an SDK floor of >=3.13.0
```

## Cycle 2 — RED: the un-reflowed lib tree fails the 3.13 format gate

The same floor selects the tall-style formatter, so the pre-PR lib sources are
not a fixed point of it. Checked by restoring `zorphy/lib/` from the base and
running the CI format gate verbatim.

**RED evidence (command run, output excerpted):**

```bash
dart format --output=none --set-exit-if-changed lib/
```

  → `Changed lib/src/… (9 changed)` on the base sources — exactly the nine
  files this PR reflows:

```text
Changed lib/src/cli/generators/entity_template_generator.dart
Changed lib/src/cli/services/doctor_service.dart
Changed lib/src/cli/services/field_normalizer.dart
Changed lib/src/cli/services/project_validator.dart
Changed lib/src/cli/services/version_checker.dart
Changed lib/src/emission/boundary_codec_emitter.dart
Changed lib/src/emitters/mock_fixture_emitter.dart
Changed lib/src/mcp/zorphy_mcp_server.dart
Changed lib/src/merge/merge_strategy.dart
Formatted 63 files (9 changed) in 0.49 seconds.
```

## Cycle 3 — RED: the release artifacts still advertise the previous line

`release_artifacts_test.dart` reads `zorphy/pubspec.yaml`'s version and requires
every README/docs install snippet to agree with it. With the version at `3.1.0`
and the snippets untouched, the CI `test` job on the PR head `3285d86` (the
`dart test` step) reported two reds — the snippet sync and the dependency pin:

**RED evidence (CI `test` job output, excerpted):**

```text
❌ test/release/release_artifacts_test.dart: README install snippets (release artifact) every install snippet advertises the version being released
Expected: '^3.1.0'
  Actual: '^3.0.5'
    Which: is different.
README.md advertises zorphy: ^3.0.5 but the release ships 3.1.0 — publish.sh must sync it with the release commit

❌ test/release/dependency_constraints_unchanged_test.dart: 3.0.0 dependency constraint pins zorphy and zorphy_annotation pin the 3.0.0 dependency constraints
  Expected: { 'zorphy_annotation': '^3.0.5', … }
    Actual: { 'zorphy_annotation': '^3.1.0', … }
```

## Cycle 4 — GREEN

With the floors at `>=3.13.0`, the tall-style reflow applied, the internal
constraint and the four version-carrying docs synced to `^3.1.0`, and the
pubspec version at `3.1.0`:

```bash
dart test test/release/sdk_floor_alignment_test.dart
dart test test/release/dependency_constraints_unchanged_test.dart test/release/release_artifacts_test.dart
```

  → `00:00 +3: All tests passed!` and `00:00 +8: All tests passed!`

`dart format --output=none --set-exit-if-changed lib/` now reports
`Formatted 63 files (0 changed)`.

## Out of scope

- The tall-style reflow deliberately touches only `zorphy/`'s own lib and test
  sources, which is what the CI `format` job covers; `zorphy_annotation/` and
  `zorphy_migrator/` carry no lib reflow in this PR.
- `zorphy_annotation`'s pre-existing red (`annotations_test`: "no archetype
  declares a codegen toggle parameter") reproduces identically on the pristine
  `3.0.5` base and is unrelated to the floor — it reads annotation source, not
  the pubspec.
