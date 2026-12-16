# Spec 1162 — tool_dispatch survivors: TDD cycle log

Feature: kill the three undetected mutants the sweep measures for
`zorphy/lib/src/mcp/zorphy_mcp_server/tool_dispatch.dart`, honestly (AGENTS.md
rule 8) — a named seam asserted directly, never an exclusion.

The file's census measures three mutants:

| Line | Mutant |
|---|---|
| 40 | `Exception` -> `!(Exception)` |
| 40 | `ArgumentError` -> `!(ArgumentError)` |
| 45 | `'content': [ {'type': 'text', 'text': 'Error: $message'} ]` -> `'content': []` |

## Cycle 1 — the error result is assertable directly

The formatting lived in the private `_callTool` catch. The dispatch raises only
`ArgumentError` (unknown tool) and `StateError` (tool failures), so no
end-to-end test can reach the `Exception` / `ArgumentError` alternatives, and
none can see the result shape without a tool that fails in a controlled way.
`toolErrorResult` is that seam.

**RED evidence (commands run):**

```text
$ dart test -j 2 test/runtime/tool_dispatch_test.dart   # before the seam existed
  → `00:00 +0 -1: Some tests failed.` (test/mcp/zorphy_mcp_server/tool_dispatch_test.dart:25:24: Error: Method not found: 'toolErrorResult'.)
```

**GREEN:** every declared prefix is fed its own error text and the result shape
is pinned.

```text
$ dart test -j 2 test/runtime/tool_dispatch_test.dart test/mcp/zorphy_mcp_server/tool_dispatch_test.dart
  → `00:00 +4: All tests passed!`
```

## Cycle 2 — the sweep detects all three mutants

**RED:** the ratchet's run
(https://github.com/arrrrny/zorphy/actions/runs/49844507243) reported the two
matcher mutants undetected, and a no-op census of the file measures all three.

**GREEN:**

```text
$ cd zorphy && dart run mutation_test /tmp/issue-1162-68deef34-9d19-4138-88c9-557461157f22-work/green.xml -f all -o /tmp/issue-1162-68deef34-9d19-4138-88c9-557461157f22-work/green-out
Found 3 mutations in 1 source files!
lib/src/mcp/zorphy_mcp_server/tool_dispatch.dart : 3 mutations
OK: 0/3 (0.00%) mutations were not detected!
Undetected Mutations: 0 (0.00%)
Success: true, Quality rating: A
```
