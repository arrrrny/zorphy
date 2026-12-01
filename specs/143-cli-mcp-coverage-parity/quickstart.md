# Quickstart: validating CLI/MCP coverage parity

## Prerequisites

- Dart 3.14 on PATH (`dart --version`).
- A clean checkout of the branch `feat/cli-mcp-coverage-parity`.

## Run the suite

```bash
cd zorphy
dart pub get
dart test -j 1 --timeout 180s test/cli/          # the whole CLI + MCP surface
dart test -j 1 test/cli/mcp_tool_catalog_test.dart  # the parity gate alone
```

Expected: every test passes; the catalog test fails if any advertised tool lacks a test.

## Manual end-to-end check (an agent's journey)

In a scratch project (`pubspec.yaml` with a name and an sdk constraint), start the server
and send one JSON-RPC line per step:

```bash
Z=/path/to/zorphy
printf '%s\n' \
 '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"create_entity","arguments":{"name":"Probe","fields":[{"name":"id","type":"String"}]}}}' \
 '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"add_field","arguments":{"name":"Probe","fields":[{"name":"count","type":"int"}]}}}' \
 '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"build","arguments":{}}}' \
 '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"validate","arguments":{}}}' \
 | dart --packages=$Z/.dart_tool/package_config.json run $Z/bin/zorphy_mcp_server.dart
```

Expected, in order: the entity is created with one field, the field is added, `build`
reports success, `validate` reports no problems — the same journey a shell user runs with
`zorphy create` → `add-field` → `build` → `validate`.

## Definition of done

- `dart test -j 1 test/cli/` green.
- Every tool in `contracts/tool-catalog.md` appears in `tools/list` and in the test suite.
- One pull request carries the tools, the tests and the catalog documentation.