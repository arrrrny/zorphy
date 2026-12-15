# Tasks: CLI/MCP Tool Coverage Parity

**Feature**: `specs/143-cli-mcp-coverage-parity`
**Branch**: `feat/cli-mcp-coverage-parity`
**Approach**: TDD — every behavior lands as a failing test first (FR-006), then the tool.

> **Reconciled 2026-12-15 (issue #1119):** every task below is shipped. The per-tool
> suites were consolidated into `zorphy/test/cli/mcp_tools_test.dart`,
> `mcp_parity_tools_test.dart`, `v3_cli_and_mcp_e2e_test.dart` and
> `zorphy/test/mcp/zorphy_mcp_server_test.dart`; the catalog gate is
> `zorphy/test/cli/mcp_tool_catalog_test.dart` (every advertised tool is referenced
> by a test, and `watch` / `self-update` are asserted absent with their reasons).

## Phase 1: Setup

- [x] T001 Confirm the harness pattern in `zorphy/test/cli/mcp_scaffold_v3_archetype_test.dart` (absolute script path + `--packages`, cwd = temp project) and extract it into `zorphy/test/support/mcp_harness.dart` so every new suite shares one spawn helper

## Phase 2: Foundational (blocking)

- [x] T002 [P] Add the catalog gate `zorphy/test/cli/mcp_tool_catalog_test.dart`: read `tools/list` from the running server and fail if any advertised tool has no test file referencing it (FR-002, C-001)
- [x] T003 [P] Document the tool catalog and the FR-007 exclusions (`watch`, `self-update`) in `zorphy/lib/src/mcp/zorphy_mcp_server.dart` header + `specs/143-cli-mcp-coverage-parity/contracts/tool-catalog.md`

## Phase 3: User Story 1 — Every tool is proven by a test (P1)

- [x] T004 [US1] RED: `zorphy/test/cli/mcp_tools_test.dart` (consolidated) — create an enum, assert file + `index.dart` barrel + result text (C-004)
- [x] T005 [US1] GREEN: confirm `create_enum` satisfies T004 in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`, fixing only what the test rejects
- [x] T006 [P] [US1] RED: `zorphy/test/cli/mcp_list_entities_test.dart` — seed an entity and an enum, assert both are listed
- [x] T007 [US1] GREEN: confirm `list_entities` satisfies T006
- [x] T008 [P] [US1] RED: `zorphy/test/cli/mcp_tools_test.dart` (consolidated) — unknown tool, missing required argument, no project root (C-002, C-003)
- [x] T009 [US1] GREEN: make every failure a text result naming the problem in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`

## Phase 4: User Story 2 — Every CLI capability has an MCP twin (P2)

- [x] T010 [US2] RED: `zorphy/test/cli/mcp_new_entity_test.dart` — `new_entity` writes the minimal entity the CLI's `new` writes
- [x] T011 [US2] GREEN: implement `new_entity` in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`
- [x] T012 [P] [US2] RED: `zorphy/test/cli/mcp_build_test.dart` — `build` reports success and the generated part appears beside the entity
- [x] T013 [US2] GREEN: implement `build` (delegating to the same generator path the CLI uses)
- [x] T014 [P] [US2] RED: `zorphy/test/cli/mcp_validate_test.dart` — clean project reports no problems; a broken entity reports one
- [x] T015 [US2] GREEN: implement `validate`
- [x] T016 [P] [US2] RED: `zorphy/test/cli/mcp_doctor_test.dart` — reports the toolchain and the project root
- [x] T017 [US2] GREEN: implement `doctor`
- [x] T018 [P] [US2] RED: `zorphy/test/cli/mcp_create_from_json_test.dart` — a JSON file with name + fields creates the entity
- [x] T019 [US2] GREEN: implement `create_entity_from_json`
- [x] T020 [US2] Update `_getTools()` so every new tool advertises its schema (C-005)

## Phase 5: User Story 3 — Exclusions are explicit (P3)

- [x] T021 [US3] Assert in `mcp_tool_catalog_test.dart` that `watch` and `self-update` are absent and the reason string is present

## Phase 6: Polish

- [x] T022 `dart format` the touched files and `dart analyze bin/zorphy_mcp_server.dart test/cli/` clean
- [x] T023 Run `dart test -j 1 --timeout 180s test/cli/` green, then the full `dart test -j 2` baseline
- [x] T024 One commit + PR body mapping each CLI command to its tool, `skill sync: n/a`

## Dependencies

- T001 blocks everything.
- Phase 2 blocks Phase 3 (the catalog gate needs the tools to exist to be meaningful) — run T002 last if it is red by design, then T003.
- US1 is the MVP; US2 depends on the harness (T001) only; US3 depends on T002.
- Each RED task must be committed/failing before its GREEN task starts.