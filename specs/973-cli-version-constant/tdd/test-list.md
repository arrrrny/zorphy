# TDD Test List — 973: the CLI banner reports the package version

Feature: `zorphy --version` and the MCP server's `serverInfo` answered `3.0.0`
while the published package was `3.3.6`. Two private constants carried the same
fact as `pubspec.yaml`, and neither moved when the version did — so the CLI also
fed `3.0.0` to `VersionChecker`, which then told every user an upgrade to
`3.3.6` was available (and would keep doing that at every release).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
| --- | --- | --- | --- |
| 1 | the shared constant equals the version `pubspec.yaml` publishes | `zorphy/test/version_test.dart` | green |
| 2 | the shared constant is a plain semantic version | `zorphy/test/version_test.dart` | green |
| 3 | `zorphy --version` prints the shared constant, so it cannot drift | `zorphy/bin/zorphy_cli.dart` (smoke: `dart run bin/zorphy_cli.dart --version`) | green |
| 4 | the MCP server reports the same constant in `serverInfo` | `zorphy/lib/src/mcp/zorphy_mcp_server.dart` (same constant, no second copy) | green |

## Not covered by a test, and why

`lib/src/version.dart` produces **0 mutants** (`mutation_test --dry`, measured):
the builtin rule set does not mutate a string literal, and the file holds one.
Its behaviour is pinned instead by the pair above, which fails on a stale
constant (`Expected: '3.3.6' Actual: '3.3.5'`, run in the cycle log).
