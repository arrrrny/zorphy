---
feature: 810-sdk-floor-3-13
branch: feat/issue-810
loop: outside-in
spec_criteria: 3
suite_baseline: green
---
# Test List — 810: raise the zorphy family SDK floor to 3.13

Behaviour under change: the declared language floor of the three
version-locked packages moves from `>=3.12.0` to `>=3.13.0`, carried by the
`3.1.0` version bump. A `3.12.x` resolution must stop being allowed and every
released artifact must advertise the new line. The `zorphy/lib/**` diff in this
PR is the Dart 3.13 tall-style formatter reflow those packages' sources, not a
behaviour change; the CI `format` job is the gate that pins it.

## Outer loop: acceptance behaviours

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `zorphy` declares `environment: sdk` `>=3.13.0 <4.0.0`: `3.13.0` allowed, `3.12.0` and `3.8.0` rejected | floor | structural | DONE | `zorphy/test/release/sdk_floor_alignment_test.dart` (`zorphy declares an SDK floor of >=3.13.0`) |
| A2 | `zorphy_migrator` declares the same floor, so the family stays aligned | floor | structural | DONE | `zorphy/test/release/sdk_floor_alignment_test.dart` (`zorphy_migrator declares an SDK floor of >=3.13.0`) |
| A3 | Every resolved direct runtime dependency (`analyzer`, `build`, `source_gen`, `dart_style`, `code_builder`, `meta`) still admits the `3.13.0` floor, and the floor-compatible analyzer fixture does too | floor | structural | DONE | `zorphy/test/release/sdk_floor_alignment_test.dart` (`resolved direct dependencies support the 3.13.0 floor`) |

## Driven by the change, not by the spec

| behavior | test |
|----------|------|
| The zorphy dependency pin tracks the internal `zorphy_annotation: ^3.1.0` constraint the bump sets | `zorphy/test/release/dependency_constraints_unchanged_test.dart` |
| Every README/docs install snippet advertises `^3.1.0`, the version being released | `zorphy/test/release/release_artifacts_test.dart` (`every install snippet advertises the version being released`) |
| The release changelog carries a `## [3.1.0]` section for the GitHub release body | `zorphy/test/release/release_artifacts_test.dart` (`the release changelog carries a section for the released version`) |
| The zorphy sources are a fixed point of the 3.13 formatter the raised floor selects | CI `format` job — `dart format --output=none --set-exit-if-changed .` |
| All three packages stay version-locked at `3.1.0` with matching internal constraints | `zorphy/test/release/version_sync_test.dart`, `scripts/check_version_sync.sh` |

## RED evidence

See `tdd/cycle-log.md`: the `3.13.0` assertions failing against the `>=3.12.0`
pubspecs, the un-reflowed `lib/` tree failing the CI format gate on exactly the
nine files this PR reflows, and the CI `test` job's snippet/constraint reds.

## Out of scope

- Reflowing `zorphy_annotation/` and `zorphy_migrator/` lib sources under the
  3.13 formatter: the CI `format` job only covers `zorphy/`, and neither package
  carries a lib reflow in this PR.
- `zorphy_annotation`'s pre-existing red (`annotations_test`: "no archetype
  declares a codegen toggle parameter"), which reproduces on the pristine
  `3.0.5` base.
