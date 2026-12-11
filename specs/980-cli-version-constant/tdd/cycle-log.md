# Cycle Log — 980: the CLI banner reports the package version

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-10. Issue: arrrrny/zorphy#980 (found while auditing the v3.3.6
release artifacts; the directory was renumbered from 973, which belongs to an
unrelated ratchet change).

---

## Cycle 1 — `zorphy --version` answered 3.0.0 while the package was 3.3.6

**RED evidence.** The release pairs the shipped constant with the version the
package publishes, and the constant answered the old number. Written with
`3.0.0` — the value both files actually carried — the pair fails:

- `cd zorphy && dart test test/version_test.dart`
  → `00:00 +1 -1: Some tests failed.` —
  `Expected: '3.3.6'  Actual: '3.0.0'  Differ at offset 2`, under
  `bump both together: a published version whose CLI banner answers an older
  number is the drift this test exists to stop`.

The same drift, seen from the released artifact:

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

---

## Cycle 2 — RED: the 3.3.8 release bumped the pubspec and left the constant

**Red step.** The release tooling moved `version:` and nothing else, so the
published 3.3.8 carries `const String packageVersion = '3.3.6';`. The pair the
first cycle introduced is what caught it, on master, minutes after the publish.

**RED evidence (CI run 48773158607, `Dart CI` → `analyze_and_test`, and again in
`analyzer_compat (14)`), on the release commit `667d2d0`:**

```
❌ test/version_test.dart: the package version constant matches pubspec.yaml (failed)
  Expected: '3.3.8'
    Actual: '3.3.6'
```

**GREEN step.** Bump the constant with the manifest, in the one place a release
bumps the manifest:

- `zorphy/lib/src/version.dart` — `const String packageVersion = '3.3.8';`
- `scripts/publish.sh` — `update_package` rewrites
  `^const String packageVersion = '<v>';$` in `<pkg>/lib/src/version.dart` right
  after it rewrites `version:` in `<pkg>/pubspec.yaml`, so the next release
  cannot ship a banner that answers the previous version.

**GREEN evidence.**

- `cd zorphy && dart test test/version_test.dart`
  → `00:00 +2: All tests passed!`
- `bash -n scripts/publish.sh` → `publish.sh syntax OK`
- the release path itself: `update_package` runs the same `safe_sed` on both
  files, and `zorphy/test/version_test.dart` fails a divergence.
