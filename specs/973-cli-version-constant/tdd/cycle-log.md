# Cycle Log — 973: the CLI banner reports the package version

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-10. Issue: arrrrny/zorphy (no issue filed; found while auditing
the v3.3.6 release artifacts).

---

## Cycle 1 — `zorphy --version` answered 3.0.0 while the package was 3.3.6

**RED evidence.** The released CLI, activated from pub, disagrees with the
package it came from:

```
$ dart pub global activate zorphy 3.3.6
Activated zorphy 3.3.6.
$ zorphy --version
Zorphy CLI version 3.0.0
```

Two sources carried the same fact and neither moved with the release:

- `zorphy/bin/zorphy_cli.dart:18` — `const String _version = '3.0.0';`
- `zorphy/lib/src/mcp/zorphy_mcp_server.dart:25` — `const String _version = '3.0.0';`

The banner is not cosmetic: `bin/zorphy_cli.dart:682` passes it to
`VersionChecker(currentVersion: _version)`, so every run compared `3.0.0`
against the registry and reported an upgrade that had already been installed,
and the MCP server handed `3.0.0` to every client in `serverInfo`.

**GREEN step.** One constant, pinned to the pubspec:

- `zorphy/lib/src/version.dart` — `const String packageVersion = '3.3.6';`,
  exported from `lib/zorphy_cli.dart`.
- `zorphy/bin/zorphy_cli.dart` — the local constant is gone; the banner and
  `VersionChecker` read `packageVersion`.
- `zorphy/lib/src/mcp/zorphy_mcp_server.dart` — `_version` is now an alias of
  `packageVersion`, so there is no second copy to forget.
- `zorphy/test/version_test.dart` — the pair for `lib/src/version.dart`: it
  reads `version:` out of `pubspec.yaml` and requires equality.

**GREEN evidence.**

- `cd zorphy && dart run bin/zorphy_cli.dart --version`
  → `Zorphy CLI version 3.3.6`
- `cd zorphy && dart test test/version_test.dart`
  → `00:00 +2: All tests passed!`
- the drift the test exists to stop, reproduced by writing `3.3.5` into the
  constant:
  `Expected: '3.3.6'  Actual: '3.3.5'` — the suite fails, so a bump that
  forgets this file cannot ship.
- `cd zorphy && dart analyze lib/src/version.dart test/version_test.dart lib/zorphy_cli.dart lib/src/mcp/zorphy_mcp_server.dart bin/zorphy_cli.dart`
  → `No issues found!`
