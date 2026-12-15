---
title: The MCP Server
---

`zorphy` ships a Model Context Protocol server, so an agent can scaffold,
inspect and build Zorphy projects with the same capabilities as the CLI. The
implementation lives in `zorphy/lib/src/mcp/`; `bin/zorphy_mcp_server.dart` is
the entry point.

## Running it

With the package activated globally:

```bash
dart pub global activate zorphy
dart pub global run zorphy:zorphy_mcp_server
```

For a desktop MCP client, compile a native executable and point the client at
it:

```bash
cd zorphy
./build_mcp.sh   # -> bin/zorphy_mcp_server
```

```json
{
  "mcpServers": {
    "zorphy": { "command": "/absolute/path/to/zorphy/bin/zorphy_mcp_server" }
  }
}
```

The server speaks JSON-RPC over stdio: `initialize`, `tools/list` and
`tools/call`. A tool that fails returns a text result naming the problem, never
a dropped connection; an unknown method returns a JSON-RPC error, and malformed
JSON gets no response at all.

## Tools

| Tool | What it does |
| --- | --- |
| `create_entity` | scaffold a v3 archetype (`entity`, `value`, `union`, `state`, `intent`) with fields, variants, principal key and replay safety |
| `new_entity` | write the minimal entity the CLI's `new` writes |
| `create_enum` | create an enum and add it to the barrel |
| `add_field` | add fields to an existing entity |
| `create_entity_from_json` | create an entity from a JSON description |
| `list_entities` | list the entities and enums in a project |
| `build` | run generation and report the generated part |
| `validate` | validate a project and report every problem |
| `doctor` | report the toolchain and the project root |
| `migrate_v3` | rewrite v2 annotations and codecs to the v3 surface |

`create_entity` takes `name` and `archetype` as required arguments, plus
optional `principalKey`, `replaySafe`, `fields`, `variants`, `extends`,
`outputDir` and `dryRun`. Fields are `{name, type}` objects; variants are
`"Variant:field:type"` strings or `{name, fields}` objects. Each tool's full
schema is advertised in `tools/list`.

## Deliberate exclusions

`watch` and `self-update` are not exposed, and the reason is recorded in the
server source:

- `watch` is a blocking file-watch loop that never returns a result;
- `self-update` replaces the running binary mid-session.

`test/cli/mcp_tool_catalog_test.dart` fails if either reappears, and the parity
suite proves every remaining CLI capability has its MCP twin.
