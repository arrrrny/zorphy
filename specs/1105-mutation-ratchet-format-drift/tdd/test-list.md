# TDD Test List — 1105: mutation ratchet format drift

Feature: the mutation sweep's format preflight must hold on the committed
tree, asserted by the suite instead of only by the sweep that aborts on it.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The manifest keeps a non-writing format check reached through its first rung | `zorphy/test/release/mutation_scope_format_test.dart` | COMPLETE |
| 2 | Every source in `mutation-scope.xml` is `dart format` clean | `zorphy/test/release/mutation_scope_format_test.dart` | COMPLETE |
| 3 | The whole-tree format check the CI `format` job runs exits 0 | CI `format` job (`dart format --output=none --set-exit-if-changed .`) | COMPLETE |
