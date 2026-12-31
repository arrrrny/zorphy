# TDD Cycle Log — Issue #1558 (identifier validation + derived subtype confinement)

Issue: arrrrny/zorphy#1558. Entity and explicit-subtype names could carry `/` or `..` into generated class names and derived paths. The CLI could emit an unparsable class and MCP could derive a subtype target outside the workspace root.

## Cycle 1 — reject unsafe names before generation and confine every derived subtype

**RED evidence.** Pre-fix commit `9eeeafb8` (test-only) ran the paired CLI and MCP suites:

- `cd zorphy && dart test -j 2 test/cli/entity_creator_test.dart test/mcp/zorphy_mcp_server/entity_tools_test.dart -n "issue #1558"` → `00:00 +1 -4: Some tests failed.`
- Three CLI cases expected `Invalid entity name` / `Invalid subtype name` but received Dart formatter parse errors from generated names containing `/` or `..`.
- The MCP create_entity case expected an `outside the workspace root` confinement error but received the same generated-source parse error instead.

**GREEN step.** `_validateConfig` now validates the formatted entity and every explicit-subtype name as a Dart identifier before generation. MCP `_createEntity` derives and confines the exact subtype target names that `generateSubtypeFiles` will write, not only the parent entity target.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/cli/entity_creator_test.dart` → `00:00 +35: All tests passed!` (includes 4 #1558 CLI cases).
- `cd zorphy && dart test -j 2 test/mcp/zorphy_mcp_server/entity_tools_test.dart` → `00:00 +12: All tests passed!` (includes the #1558 MCP escape case).
- `dart format --output=none --set-exit-if-changed` over the 4 touched Dart source/test files → exit 0.
