# Implementation Plan: CLI/MCP Tool Coverage Parity

**Branch**: `feat/cli-mcp-coverage-parity` (spec dir `143-cli-mcp-coverage-parity`)
**Created**: 2026-11-29

## Summary

Close the gap between zorphy's shell surface (11 CLI commands) and its MCP surface
(4 tools): add MCP tools that mirror the in-scope CLI capabilities, and give every
advertised tool a test that drives the real server over stdio. Work lands as one PR,
red-first.

## Technical Context

- **Language/toolchain**: Dart 3.14 (`/usr/local/share/flutter/bin/dart`), `package:test`.
- **Surface under change**: `zorphy/lib/src/mcp/zorphy_mcp_server.dart` (stdio JSON-RPC, line
  delimited) and `zorphy/bin/zorphy_cli.dart` (11 commands, read-only reference).
- **Test harness**: spawn `dart --packages=<zorphy>/.dart_tool/package_config.json run
  <abs>/bin/zorphy_mcp_server.dart` with a temp project as cwd — the pattern proven by
  `test/cli/mcp_scaffold_v3_archetype_test.dart`.
- **In scope (CLI → MCP)**: `create`→`create_entity`, `new`→`new_entity`,
  `enum`→`create_enum`, `add-field`→`add_field`, `list`→`list_entities`,
  `build`→`build`, `from-json`→`create_entity_from_json`, `validate`→`validate`,
  `doctor`→`doctor`.
- **Out of scope**: `watch` (blocking loop), `self-update` (replaces the running
  binary) — FR-007.
- **Unknowns**: none blocking. Tool naming follows the existing snake_case convention.
- **Test command**: `dart test -j 1 --timeout 180s test/cli/` from `zorphy/`
  (`.specify/memory/tdd-profile.md`, stack `zorphy`).

## Constitution Check

`.specify/memory/constitution.md` is still the unfilled template (no named principles or
gates), so there is no gate to violate. The repo-level rules that do apply are honored:
`code_builder`-only emission in the generator (untouched here — the MCP server is a
scaffolder, not an emission path), zero `dart:mirrors`, deterministic assertions, and
the wire-capability matrix (untouched).

## Project Structure

### Documentation (this feature)

```
specs/143-cli-mcp-coverage-parity/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── checklists/requirements.md
├── contracts/tool-catalog.md
└── tdd/test-list.md          (created by the TDD loop)
```

### Source Code

```
zorphy/
├── bin/zorphy_mcp_server.dart          # + new tools, + catalog docs
└── test/cli/
    ├── mcp_scaffold_v3_archetype_test.dart   # existing (create_entity, add_field)
    ├── mcp_tool_catalog_test.dart            # new: every advertised tool is tested
    ├── mcp_create_enum_test.dart             # new
    ├── mcp_list_entities_test.dart           # new
    ├── mcp_new_entity_test.dart              # new
    ├── mcp_build_test.dart                   # new
    ├── mcp_validate_test.dart                # new
    ├── mcp_doctor_test.dart                  # new
    └── mcp_create_from_json_test.dart        # new
```

## Complexity Tracking

None — the change is additive: one dispatch case per new tool plus a shared harness
helper, no new dependencies.