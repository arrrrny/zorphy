---
feature: 1114-mcp-cli-resource-hygiene
branch: feat/issue-1114
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 7
planned_at: 40b39c37
updated_at: 40b39c37
suite_baseline: green
---
# Test List — 1114: stdio/process lifecycle and swallowed exceptions

Backfilled from `tdd/cycle-log.md` (issue #392, scope B). Every row names the
asserting test that exists today; a behavior whose test is an aggregate gate
says so instead of crediting a file that only touches it.

## Acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | The stdio loop survives a stdin stream that closes or errors mid-frame instead of throwing out of `main` | cycle 1 | example | DONE | `test/mcp/zorphy_mcp_server_test.dart` |
| A2 | A JSON-RPC error response carries no internal exception detail beyond the coded message | cycle 2 | example | DONE | `test/mcp/zorphy_mcp_server_test.dart` |
| A3 | The doctor response reports the SDK version, not the whole host `Platform.version` string | cycle 3 | example | DONE | `test/runtime/doctor_service_test.dart` |
| A4 | `_build` is bounded by a timeout and awaits the stream drain before reporting | cycle 4 | example | DONE | `test/mcp/zorphy_mcp_server_test.dart` |
| A5 | The CLI forwards termination signals to build/watch children | cycle 5 | example | DONE | `test/cli/signal_forwarding_test.dart` |
| A6 | An unreadable file skipped by the doctor is reported, not silently dropped | cycle 6 | example | DONE | `test/runtime/doctor_service_test.dart` |
| A7 | An unreadable referenced entity file surfaces as a diagnostic while resolving the hierarchy | cycle 7 | example | DONE | `test/parser/hierarchy_resolver/node_reader_types_test.dart` |

## Notes

- `test/cli/services/field_normalizer_test.dart` is the paired suite for the
  field-renaming path the doctor and the MCP tool both call; it is a
  characterization row, not one of the seven criteria, so it is not listed as an
  acceptance behavior.
