# 1162 — mutation ratchet: survivors in the promoted batch

## Problem

The ratchet promoted a batch into the mutation scope and the sweep came back
with survivors, so it reverted the promotion. The report names
`zorphy/lib/src/mcp/zorphy_mcp_server/tool_dispatch.dart:40`, the failure-prefix
matcher:

`r'^(Bad state|Exception|StateError|ArgumentError|Invalid argument\(s\)): '`

with `Exception` and `ArgumentError` each mutated to `!(…)`.

## Root cause

Per `AGENTS.md` rule 8 a survivor is a **missing assertion** or a source shape
that hides the change — never a new backlog entry. The failure formatting lived
inside the private `_callTool` catch, so no test could feed it an error: the
runtime ladder only ever raises `ArgumentError` and `StateError` from real
tools, and the `Exception` / `ArgumentError` alternatives are unreachable from
those. The file's census measures three mutants; the third is
`'content': [ … ]` -> `'content': []` in the same error result, also
unasserted.

## Fix

Extract the catch body into `toolErrorResult(Object error)`, public in the MCP
server library, and assert it directly in
`zorphy/test/mcp/zorphy_mcp_server/tool_dispatch_test.dart` (the rule 9 pair),
reached by the mutation ladder through
`zorphy/test/runtime/tool_dispatch_test.dart`. Each declared alternative is fed
its own error text, including a custom `toString` for the prefixes no Dart class
produces.

## Scope

In scope: the seam and its assertions. Out of scope: the manifest, the backlog,
the weights table and every exclusion. The measured sweep of the file reports
`0/3` undetected.
