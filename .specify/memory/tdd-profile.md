---
detected_at: 5870a52
ecosystems: [dart]
default: dart
stacks:
  dart:
    cwd: zorphy
    runner: package:test (dart test)
    single: 'dart test -n "{name}" {file}'
    file: 'dart test {file}'
    suite: 'dart test'
    watch: 'dart test --watch {file}'
    coverage: 'dart test --coverage'
    mutation: 'dart test test/runtime && dart run mutation_test --test-directory test/runtime --mutate "{files}"'
    acceptance: 'dart test test/emission test/release'
    property: glados
    approval: test/golden
    contract: test/release/wire_capability_matrix_test.dart
    test_glob: "test/**/*_test.dart"
    exemplar:
      unit: test/runtime/patch_algebra_property_test.dart
      acceptance: test/release/tdd_artifact_gate_test.dart
    helpers:
      - test/support
verified: [single, file, suite]
suite_baseline: green
suite_seconds: 143
---
# TDD Stack Profile

## Conventions to match

- Tests live under `zorphy/test/<area>/` as `<name>_test.dart`. Areas:
  `runtime/` (pure-unit wire/patch/codec, zero process spawns — the mutation
  scope), `emission/` (generated-source analyzer gates, spawn `dart compile
  exe`), `release/` (structural release gates), `generation/`, `parser/`,
  `analysis/`, `golden/`.
- Assertions use `package:test` `expect`. The suite leans on string-`contains`
  on emitted source (~70%); prefer an **evaluated** assertion (run the emitted
  program, assert its output) where the AOT probe exists
  (`provisionExampleFixture` + `dart compile exe`), and demote `contains` to a
  pre-check.
- Exemplars to imitate: `test/runtime/patch_algebra_property_test.dart` for a
  pure unit/property test, `test/release/tdd_artifact_gate_test.dart` for a
  structural release gate.
- The repo commits `pubspec.lock` on purpose — never `rm` it.

## Mutation scope (issue #392, scope C)

- **Mutation scope**: `test/runtime/` + pure-unit emitters — target < 30 s,
  zero process spawns. This is the only scope mutation runs against.
- **Proof layer** (excluded from mutation by declared scope, reported never
  hidden): `test/emission/`, `test/release/`, AOT golden — these spawn
  `dart compile exe` / `build_runner` and are mutation-intractable (143 s per
  run × hundreds of mutants). For the proof layer, the deliberate-mutant
  procedure is recorded as sampled in `specs/142-v3-0-0-refactor/tdd/verification.md`.
- `mutation:` is non-null and scoped. The first score is a **baseline, not a
  gate**; raise it per-feature (verify Phase 4 scopes mutants to the files each
  new feature changes).

## Notes and constraints

- The full suite is ~143 s; per-cycle full runs are deferred to the merge gate.
  The inner loop runs the touched slice only.
- Process-spawning test files (32 of 80) carry 5–10 min timeouts; never run
  them in the inner loop.