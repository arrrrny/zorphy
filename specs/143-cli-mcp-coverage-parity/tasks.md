# Tasks: CLI/MCP Tool Coverage Parity

**Feature**: `specs/143-cli-mcp-coverage-parity`
**Branch**: `feat/cli-mcp-coverage-parity`
**Approach**: TDD — every behavior lands as a failing test first (FR-006), then the tool.

## Phase 1: Setup

- [ ] T001 Confirm the harness pattern in `zorphy/test/cli/mcp_scaffold_v3_archetype_test.dart` (absolute script path + `--packages`, cwd = temp project) and extract it into `zorphy/test/support/mcp_harness.dart` so every new suite shares one spawn helper

## Phase 2: Foundational (blocking)

- [ ] T002 [P] Add the catalog gate `zorphy/test/cli/mcp_tool_catalog_test.dart`: read `tools/list` from the running server and fail if any advertised tool has no test file referencing it (FR-002, C-001)
- [ ] T003 [P] Document the tool catalog and the FR-007 exclusions (`watch`, `self-update`) in `zorphy/lib/src/mcp/zorphy_mcp_server.dart` header + `specs/143-cli-mcp-coverage-parity/contracts/tool-catalog.md`

## Phase 3: User Story 1 — Every tool is proven by a test (P1)

- [ ] T004 [US1] RED: `zorphy/test/cli/mcp_create_enum_test.dart` — create an enum, assert file + `index.dart` barrel + result text (C-004)
- [ ] T005 [US1] GREEN: confirm `create_enum` satisfies T004 in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`, fixing only what the test rejects
- [ ] T006 [P] [US1] RED: `zorphy/test/cli/mcp_list_entities_test.dart` — seed an entity and an enum, assert both are listed
- [ ] T007 [US1] GREEN: confirm `list_entities` satisfies T006
- [ ] T008 [P] [US1] RED: `zorphy/test/cli/mcp_error_contract_test.dart` — unknown tool, missing required argument, no project root (C-002, C-003)
- [ ] T009 [US1] GREEN: make every failure a text result naming the problem in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`

## Phase 4: User Story 2 — Every CLI capability has an MCP twin (P2)

- [ ] T010 [US2] RED: `zorphy/test/cli/mcp_new_entity_test.dart` — `new_entity` writes the minimal entity the CLI's `new` writes
- [ ] T011 [US2] GREEN: implement `new_entity` in `zorphy/lib/src/mcp/zorphy_mcp_server.dart`
- [ ] T012 [P] [US2] RED: `zorphy/test/cli/mcp_build_test.dart` — `build` reports success and the generated part appears beside the entity
- [ ] T013 [US2] GREEN: implement `build` (delegating to the same generator path the CLI uses)
- [ ] T014 [P] [US2] RED: `zorphy/test/cli/mcp_validate_test.dart` — clean project reports no problems; a broken entity reports one
- [ ] T015 [US2] GREEN: implement `validate`
- [ ] T016 [P] [US2] RED: `zorphy/test/cli/mcp_doctor_test.dart` — reports the toolchain and the project root
- [ ] T017 [US2] GREEN: implement `doctor`
- [ ] T018 [P] [US2] RED: `zorphy/test/cli/mcp_create_from_json_test.dart` — a JSON file with name + fields creates the entity
- [ ] T019 [US2] GREEN: implement `create_entity_from_json`
- [ ] T020 [US2] Update `_getTools()` so every new tool advertises its schema (C-005)

## Phase 5: User Story 3 — Exclusions are explicit (P3)

- [ ] T021 [US3] Assert in `mcp_tool_catalog_test.dart` that `watch` and `self-update` are absent and the reason string is present

## Phase 6: Polish

- [ ] T022 `dart format` the touched files and `dart analyze bin/zorphy_mcp_server.dart test/cli/` clean
- [ ] T023 Run `dart test -j 1 --timeout 180s test/cli/` green, then the full `dart test -j 2` baseline
- [ ] T024 One commit + PR body mapping each CLI command to its tool, `skill sync: n/a`

## Dependencies

- T001 blocks everything.
- Phase 2 blocks Phase 3 (the catalog gate needs the tools to exist to be meaningful) — run T002 last if it is red by design, then T003.
- US1 is the MVP; US2 depends on the harness (T001) only; US3 depends on T002.
- Each RED task must be committed/failing before its GREEN task starts.