# Tool Catalog Contract

The MCP surface is line-delimited JSON-RPC 2.0 on stdio. Every tool follows the same
envelope; only `params.arguments` and the text payload differ.

## Envelope

Request:

```json
{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"<tool>","arguments":{…}}}
```

Success:

```json
{"jsonrpc":"2.0","id":1,"result":{"content":[{"type":"text","text":"…"}]}}
```

Failure: the same shape, with a text body starting `Error: ` naming the problem. The
connection stays open.

## Per-tool contract

| Tool | Required | Optional | Success text contains |
|---|---|---|---|
| `create_entity` | `name` | `fields[]`, `sealed`, `extends`, `explicitSubTypes` | `Created entity: <Name>`, `Path: …` |
| `new_entity` | `name` | — | `Created entity: <Name>`, `Path: …` |
| `create_enum` | `name`, `values[]` | — | `Created enum: <Name>`, `Values: …` |
| `add_field` | `name`, `fields[]` | — | the updated field list |
| `list_entities` | — | — | `Entities (n)` and `Enums (n)` sections |
| `build` | — | — | success line, or the generator's first complaint |
| `create_entity_from_json` | `path` | — | `Created entity: <Name>`, `Fields: n` |
| `validate` | — | — | `No problems found` or one line per problem |
| `doctor` | — | — | toolchain lines (dart version, project root) |

## Invariants

- **C-001** Every advertised tool has at least one test (FR-002).
- **C-002** A missing required argument fails with a message naming that argument.
- **C-003** A call outside a project root reports the missing project.
- **C-004** No tool writes outside the project root it was started in.
- **C-005** `tools/list` and the catalog documentation name the same tool set.