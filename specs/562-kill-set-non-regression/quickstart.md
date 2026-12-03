# Quickstart: Validate the Kill-Set Non-Regression Guard

## Prerequisites
- Dart 3.14 SDK, git, bash.
- A mutation xunit report for a base and a head revision (any scoped file set).

## Run the guard test (red-green)
```bash
cd zorphy
dart test test/release/kill_set_non_regression_guard_test.dart
```
Expected: the test builds throwaway git repos + synthetic xunit reports and asserts:
1. A PR that deletes kill-set assertions for a scoped file → guard exits 1, names the file.
2. Reverting the deletion → guard exits 0.
3. A PR that only adds tests → guard exits 0.
4. A simplification that lowers the file's mutant total → guard exits 0 (SIMPLIFICATION).
5. A missing head report for a touched scoped file → guard exits 2 (fail closed).

## Run the guard directly
```bash
bash scripts/check_kill_set_non_regression.sh --base <base> --head <head> \
  --base-report base.xml --head-report head.xml
echo $?   # 0 pass, 1 regression, 2 usage/missing
```

## Wire into CI
Add a `kill_set_non_regression` job to `.github/workflows/ci.yaml` that runs the guard
over the PR's base/head reports; a non-zero exit blocks merge like `mutation_gate`.

## Acceptance mapping
- SC-001/SC-003: scenarios 1–3.
- SC-004: scenario 4.
- FR-007: scenario 5.
