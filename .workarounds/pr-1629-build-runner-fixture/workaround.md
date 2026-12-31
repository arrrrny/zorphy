---
slug: "pr-1629-build-runner-fixture"
status: active # active | ready | reverted | obsolete
created: "2026-12-31"
reverted_at: ""
severity: medium # low | medium | high | critical
owner_repo: "arrrrny/zorphy"
issue_url: "https://github.com/arrrrny/zorphy/issues/1684"
issue_number: 1684
files:
  - "zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart:157"
markers:
  - "WORKAROUND(pr-1629-build-runner-fixture)"
---

# Workaround: PR #1629 build_runner offline fixture misfire

## Why

- **Misfire symptom**: The analyzer-compat 14 leg fails the `build --clean runs clean then build (real subprocess)` MCP test before it reaches the intended build_runner failure.
- **Command that failed**: `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart` in CI run `52771603234`, job `163490311579`.
- **Root cause**: The temporary fixture in `more_tools_test.dart` pins `build_runner: 2.17.1`, which is unavailable to the fixture's `dart pub get --offline` resolution. The package fixture convention now uses `build_runner: ^2.17.2`.
- **Why blocked now**: The offline fixture must resolve without changing the MCP runner or weakening the test's ghost-builder assertion.

## What

- `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` now uses `build_runner: ^2.17.2` in the temporary fixture.
- The nonexistent `ghost:fake` builder and the MCP clean/build assertion remain unchanged.
- Inline marker is at the fixture setup:

```text
WORKAROUND(pr-1629-build-runner-fixture): https://github.com/arrrrny/zorphy/issues/1684 — .workarounds/pr-1629-build-runner-fixture/workaround.md
```

## Upstream / Tracking Issue

- **Issue**: https://github.com/arrrrny/zorphy/issues/1684
- **Owner repo**: `arrrrny/zorphy`
- **Release / condition to unblock**: Canonicalize the test fixture dependency and verify the exact MCP test file plus analyzer-compat job.

## Proper Implementation Plan

1. Replace the temporary fixture pin with the canonical package-compatible build_runner constraint.
2. Remove the workaround marker after issue #1684 is closed and the fixture is canonical.
3. Keep the ghost-builder clean/build assertion as the real MCP runner regression.

## Exit Criteria

- [ ] Issue #1684 is closed or the fixture pin is verified canonical elsewhere.
- [ ] Zero `WORKAROUND(pr-1629-build-runner-fixture)` markers remain after proper remediation.
- [ ] `test/mcp/zorphy_mcp_server/more_tools_test.dart` passes.
- [ ] The analyzer-compat 14 leg reaches and passes the MCP clean/build test.
