# 1557 — MCP validate confines sourceDirs to the workspace root: cycle log

Issue: arrrrny/zorphy#1557. Scope: `zorphy/lib/src/mcp/zorphy_mcp_server/more_tools.dart`
(`_validate`) + its paired test `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart`.

## Cycle 1 — RED: the confinement tests fail on the unfixed tree

The regression tests were written first and run against the unmodified tree
(base `4bb94211`, the fork point of `fix/issue-1557`).

**RED evidence** (commands run):

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart`
  with `more_tools.dart` checked out at the unfixed base
  → `00:33 +16 -4: Some tests failed.` — four escapes that must be rejected
  are not rejected (the scanner reports the outside tree as a success):
  - `validate confines sourceDirs to the workspace root (issue 1557) rejects an absolute sourceDirs outside the workspace and never scans it`
  - `validate confines sourceDirs to the workspace root (issue 1557) rejects a ../ traversal in sourceDirs that escapes the workspace`
  - `validate confines sourceDirs to the workspace root (issue 1557) rejects a sourceDirs symlink that escapes the workspace`
  - `validate confines sourceDirs to the workspace root (issue 1557) resolves sourceDirs against the directory argument (pins the confinement join)`

  The `still accepts valid workspace-relative sourceDirs (AC2)` control passes
  on the unfixed tree (valid relative dirs were never broken).

## Cycle 2 — GREEN: confine each effectiveSourceDirs entry before the scanner runs

`_validate` now confines every entry of `effectiveSourceDirs` with
`confineWorkspacePath(p.join(directory, dir), argument: 'sourceDirs')` before
constructing `ProjectValidator` — the issue's prescribed implementation.
`p.join` resets on an absolute entry, so an absolute dir stays
absolute-and-outside and is refused, as are `../` traversals and symlink
escapes (all verified against the pinned `package:path`, whose `join('/ws','/etc')`
is `/etc`).

**GREEN evidence**

- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart`
  → `00:33 +20: All tests passed!` (the same file, fix applied).

## Mutation / operator verification (more_tools.dart is in mutation-scope.xml)

Every changed operator and the assertion that kills its mutant:

- removing the confinement loop → the three rejection tests go red (they would
  scan the outside tree and return a success instead of an error);
- changing the argument name `'sourceDirs'` → the rejection tests assert the
  error message contains `sourceDirs` (the `ArgumentError` names it), so the
  user-facing-string mutant is caught;
- dropping `p.join(directory, dir)` (confining the raw entry against the root
  instead of the directory) → `resolves sourceDirs against the directory
  argument` fails (it would falsely reject `../b` from a subdirectory that
  stays inside the root).

## Disclosure

- Sliced: ran `test/mcp/zorphy_mcp_server/more_tools_test.dart` (the touched
  mirror + the new tests) plus the other `validate`-calling suites; the full
  suite is deferred to the merge gate (forklift#1184).
- `dart analyze --fatal-warnings` on the two changed files: clean. The
  repo-wide analyze also reports pre-existing `example/` errors
  (`uri_does_not_exist` for unbuilt `.zorphy.dart` generated files) unrelated
  to this change — no `example/` or generated file was touched.