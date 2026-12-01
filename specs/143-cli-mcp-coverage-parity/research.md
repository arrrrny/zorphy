# Research: CLI/MCP Tool Coverage Parity

## D1 — How a test drives the MCP server

- **Decision**: spawn the real script with an absolute path and the zorphy package
  config, cwd = a throwaway project: `dart --packages=<zorphy>/.dart_tool/package_config.json
  run <abs>/bin/zorphy_mcp_server.dart`, then write one JSON-RPC line and read one line.
- **Rationale**: a relative `bin/…` path does not exist in the temp project (every call
  timed out), and without `--packages` the script cannot resolve `package:path`. This
  exact combination is proven green in `test/cli/mcp_scaffold_v3_archetype_test.dart`.
- **Alternatives**: calling the private `_callTool` directly (rejected — a client-visible
  regression would hide behind a unit test); the stale `dist/` binary (rejected — it is
  a checked-in artifact that drifts from source).

## D2 — Which CLI commands get an MCP twin

- **Decision**: `new`, `build`, `from-json`, `validate`, `doctor` get twins;
  `watch` and `self-update` do not.
- **Rationale**: a twin must be a single request/response action. `watch` never returns
  and `self-update` replaces the running process — both are hostile to the protocol and
  to the agent's control flow. FR-007 records the exclusion.
- **Alternatives**: expose `watch` as a background job (rejected — no job model in this
  server); expose `self-update` (rejected — an agent replacing its own tool mid-session
  is unrecoverable).

## D3 — Naming

- **Decision**: snake_case, verb-first, existing names untouched:
  `new_entity`, `build`, `create_entity_from_json`, `validate`, `doctor`.
- **Rationale**: matches `create_entity` / `add_field` / `list_entities`; clients can
  guess a name from the CLI command.
- **Alternatives**: `entity_new`, `codegen` (rejected — inconsistent with the surface).

## D4 — Failure reporting

- **Decision**: every tool answers with a `content[0].text` message; failures name the
  problem (missing argument, no project root, analyzer complaint). The server never
  drops the connection.
- **Rationale**: FR-004; the existing `_callTool` wrapper already converts a throw into
  an `Error: …` text result, so new tools inherit the contract.
- **Alternatives**: JSON-RPC `error` objects (rejected — the current client contract is
  text content, and changing it would break existing callers).

## D5 — Build inside a test

- **Decision**: the `build` test asserts the call reports success and that the generated
  part appears, running the generator only in a temp project. `validate` asserts a clean
  project reports no problems and a broken one reports the problem.
- **Rationale**: keeps the suite hermetic and fast enough to run with `-j 1`; the
  generator itself is covered by the existing golden/emission suites.
- **Alternatives**: run the full build_runner in every test (rejected — minutes per
  test, and the host is often loaded).