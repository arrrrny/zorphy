Scaffolding is how you turn a design decision — "this is an entity with an id and a title" — into a compilable Zorphy v3 archetype file without hand-writing boilerplate. Zorphy ships **two front-ends** over the same generation engine: a human-facing command-line tool (`zorphy_cli`) and a machine-facing **Model Context Protocol** server (`zorphy_mcp_server`) that AI agents drive over stdio. Both converge on one orchestrator, `EntityCreator`, so a scaffold produced by an agent is byte-for-byte the same shape as one produced by a developer at a terminal. This page is your practical guide to both front-ends: what each command and tool does, how the shared pipeline turns your inputs into a file, and how to choose between the CLI and MCP paths.

## Two Front-Ends, One Engine

The most important idea to internalize before you type a single command is that the CLI and the MCP server are **not** separate implementations. They are thin adapters. The CLI parses flags into an `EntityConfig`; the MCP server parses a JSON `arguments` object into the same `EntityConfig`; both then call `EntityCreator.create(...)`, which normalizes fields, resolves imports, and emits source through the `code_builder`-backed template generator. This is why the documentation can promise behavioral parity — the divergence between the two is confined to argument *shape*, never to output.

```mermaid
flowchart TD
    subgraph Humans["Developer (terminal)"]
        CLI["zorphy_cli.dart<br/>CommandRunner + flags"]
    end
    subgraph Agents["AI Agent (stdio JSON-RPC)"]
        MCP["zorphy_mcp_server.dart<br/>tools/list + tools/call"]
    end
    subgraph Shared["Shared engine (lib/src/cli)"]
        EC["EntityCreator.create()"]
        NORM["FieldNormalizer + ImportResolver"]
        GEN["EntityTemplateGenerator (code_builder)"]
        SVC["ProjectValidator / DoctorService / VersionChecker"]
    end
    CLI -->|"EntityConfig"| EC
    MCP -->|"EntityConfig"| EC
    EC --> NORM --> GEN
    CLI --> SVC
    MCP --> SVC
    GEN -->|"writes .dart + part directive"| FS[("lib/src/domain/entities")]
```

The CLI wires eleven subcommands onto Dart's `CommandRunner`, while the MCP server exposes ten tools through a JSON-RPC `switch` on `method`. Two capabilities are intentionally CLI-only — `watch` (a blocking file-watch loop that never returns a result) and `self-update` (which replaces the running binary mid-session) — because neither makes sense as a request/response tool call. Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L20-L54), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L1-L10)

## The Zero-Preset Philosophy in Practice

Every scaffold you generate is **zero-preset**: the CLI and MCP server emit a single archetype annotation plus a colocated `part` directive, and nothing else. There are no `generateJson`, `sealed`, or `nonSealed` toggles to reason about — those v2-era switches are gone. Instead you select one of five archetypes that describe *what the class is*, and the generator derives the concrete class, patches, descriptors, lenses, and wire codecs from that single decision. The archetype enum is deliberately tiny, which keeps the beginner's decision surface small. Sources: [archetype.dart](zorphy/lib/src/archetype.dart#L1-L3), [SKILL.md](zorphy/SKILL.md#L23-L28)

| Archetype | Use it when | Key input | CLI flag / MCP field |
|-----------|-------------|-----------|----------------------|
| `entity` | A domain object with identity | `principalKey` (default `id`) | `--principal-key` / `principalKey` |
| `value` | An identity-less value object | fields only | `--archetype value` / `archetype: "value"` |
| `union` | A sealed set of variants | one or more variants | `--variant` / `variants` |
| `state` | A UI/process state machine | fields + states | `--archetype state` / `archetype: "state"` |
| `intent` | A replay-safe command | explicit `replaySafe` | `--replay-safe` / `replaySafe` |

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L72-L99), [entity_config.dart](zorphy/lib/src/cli/models/entity_config.dart#L54-L78)

## Your First Scaffold: A Step-by-Step Flow

The fastest path to a working archetype is three moves: **create** the declaration, **build** to run code generation, then **list** to confirm the declaration is recognized. The diagram below traces what happens inside `EntityCreator.create` between the moment you press Enter and the moment a file lands on disk.

```mermaid
flowchart LR
    A["zorphy create<br/>-n Product --field title:String"] --> B["_validateConfig<br/>(archetype rules)"]
    B --> C["FieldNormalizer<br/>(strip $, detect ?)"]
    C --> D["ImportResolver<br/>(nested + extends)"]
    D --> E["EntityTemplateGenerator<br/>(code_builder emit)"]
    E --> F{"dryRun?"}
    F -->|"yes"| G["return path, no write"]
    F -->|"no"| H["write file +<br/>part directive"]
    H --> I["dart run build_runner build"]
```

Run these from a project that depends on `zorphy_annotation` and lists `zorphy` under `dev_dependencies` — invoking `dart run zorphy:zorphy_cli` (rather than a bare `dart run zorphy`) is what resolves the CLI inside a consuming package. The `create` command prints the written path and a two-step "next steps" reminder, and the `build` command shells out to `build_runner` with `--delete-conflicting-outputs` so stale outputs never survive a regeneration. Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L102-L144), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L69-L140), [SKILL.md](zorphy/SKILL.md#L31-L38)

## CLI Command Reference

The CLI is the right tool when a human is in the loop and wants fast, composable shell commands. Each subcommand maps to a focused slice of the engine, and most accept `--dry-run` so you can preview a write before committing it.

| Command | Purpose | Signature (abridged) |
|---------|---------|----------------------|
| `create` | Full archetype scaffold | `-n NAME [--archetype …] [--principal-key …] [--field …] [--variant …] [--dry-run]` |
| `new` | Quick minimal entity | `-n NAME [--filter] [--dry-run]` |
| `enum` | Generate a Dart enum | `-n NAME [--value …] [--dry-run]` |
| `add-field` | Extend an existing entity | `-n NAME [--field …] [--dry-run]` |
| `list` | Scan archetype annotations | `[-o DIR]` |
| `build` | Run `build_runner` | `[--clean]` (see note) |
| `watch` | Rebuild on change (CLI only) | — |
| `from-json` | Infer a scaffold from JSON | `FILE [-n NAME] [--prefix-nested] [--dry-run]` |
| `validate` | Project diagnostics | `[-d DIR] [--source …] [--json]` |
| `doctor` | Fix stale generated files | `[-d DIR] [--dry-run] [--json]` |
| `self-update` | Update the CLI in place (CLI only) | `[--check] [--json]` |

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L32-L42), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L379-L431), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L565-L655)

**`build --clean` caveat:** `_BuildCommand` constructs `dart run clean build_runner build --delete-conflicting-outputs` when `--clean` is set — the `clean` token is inserted as the first `dart run` argument, not as a separate `build_runner clean` invocation. This does **not** perform the requested clean-then-build sequence; run `dart run build_runner clean` and `dart run build_runner build` as two separate commands if you need a true clean build. The `--watch` flag is registered on `build` but never read, so `build --watch` does not watch; use the separate `watch` command for watch behavior.

The `create` command's `--field` value is a small type language. A bare `String` is a scalar; a `$`-prefixed type is a nested Zorphy object; a `$$`-prefixed type is a polymorphic (sealed) reference. `_parseFields` itself tracks `<`/`>` depth so a generic like `Map<String, int>` would survive as one token, **but** the top-level `args` list splits `--field` values at commas before `_parseFields` runs, so a comma-containing generic type such as `Map<String,int>` is still broken into fragments that fail field parsing. Use non-comma field types here, or pass such fields via a JSON sample with `from-json` (see [CLI Commands, Template Generation, and Project Diagnostics](19-cli-commands-template-generation-and-project-diagnostics)). **Always create dependency entities before the parent that references them**, or the import resolver will point at a type that does not yet exist. Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L146-L167), [CLI_QUICK_REFERENCE.md](CLI_QUICK_REFERENCE.md#L74-L114)

## The AI Agent Path: The MCP Server

When an AI agent drives Zorphy, it speaks JSON-RPC 2.0 over stdio to the MCP server. The lifecycle is standard MCP: the client sends `initialize`, receives the server's `protocolVersion` and capabilities, optionally calls `tools/list` to discover the ten available tools, then issues `tools/call` requests. Every request is **serialized** onto a single future chain — this is a deliberate correctness guarantee, because without it a second `tools/call` could interleave its file read/write with the first and corrupt a library file (for example, `migrate_v3` overwriting a getter that a concurrent `add_field` just wrote). Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L49-L118)

```mermaid
sequenceDiagram
    participant Agent
    participant Server as MCP Server
    participant Engine as EntityCreator
    Agent->>Server: initialize
    Server-->>Agent: protocolVersion + capabilities
    Agent->>Server: tools/list
    Server-->>Agent: [create_entity, add_field, build, ...]
    Agent->>Server: tools/call create_entity {name, archetype, fields}
    Note over Server: enqueue on serial future chain
    Server->>Engine: EntityCreator.create(EntityConfig)
    Engine-->>Server: EntityResult
    Server-->>Agent: text content (path + field count)
```

The crucial difference from the CLI is **argument shape**: the MCP server takes a JSON object, not flags. A field is `{"name": "title", "type": "String"}` rather than `--field title:String`, and a trailing `?` on the type is preserved as `nullable` so object-form and string-form inputs behave identically. A tool failure is returned as a text result with `isError: true` — never a dropped connection — so the agent always gets an actionable message naming the problem. Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L285-L333), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L487-L498)

## MCP Tool Reference and CLI Parity

The MCP tool set mirrors the CLI almost one-to-one. The table below makes the mapping explicit so you can translate any CLI habit into an agent tool call, and see exactly which two commands are intentionally absent from the agent surface.

| MCP tool | CLI equivalent | Required arguments | Notes |
|----------|----------------|--------------------|-------|
| `create_entity` | `create` | `name`, `archetype` | Full archetype scaffold via code_builder |
| `new_entity` | `new` | `name` | Defaults to a single `id` field if none given |
| `create_enum` | `enum` | `name`, `values` | — |
| `add_field` | `add-field` | `name`, `fields` | Extends an existing scaffold |
| `list_entities` | `list` | — | Defaults to `lib/src/domain/entities` |
| `create_entity_from_json` | `from-json` | `path` | MCP format: decoded object must include `name` and explicit field definitions; differs from CLI `from-json` which infers fields from a sample |
| `build` | `build` | — | Returns last 5 lines of build_runner output |
| `validate` | `validate` | — | Runs `ProjectValidator` over `lib` |
| `doctor` | `doctor` | — | Always a dry run; reports health |
| `migrate_v3` | (codemod) | `path` | Dry-run unless `apply: true` |
| — | `watch` | — | Not exposed (blocking loop) |
| — | `self-update` | — | Not exposed (replaces binary) |

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L120-L283), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L1-L10)

## Before and After: The Same Scaffold, Two Front-Ends

The clearest way to see the parity is to scaffold the same `Product` entity both ways. The CLI expresses fields as repeatable `--field name:type` flags; the MCP server expresses them as a JSON array of objects. Both produce an identical `EntityConfig` and therefore an identical file.

| Aspect | CLI invocation | MCP tool call |
|--------|----------------|---------------|
| Entry | `zorphy create …` | `tools/call` → `create_entity` |
| Name | `-n Product` | `"name": "Product"` |
| Archetype | `--archetype entity` | `"archetype": "entity"` |
| Fields | `--field title:String --field price:double` | `"fields": [{"name":"title","type":"String"}, …]` |
| Preview | `--dry-run` | `"dryRun": true` |
| Output dir | `-o lib/src/domain/entities` | `"outputDir": "lib/src/domain/entities"` |

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L102-L129), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L335-L366)

## Choosing Your Path and Troubleshooting

Reach for the **CLI** when you are iterating by hand, composing pipelines in a shell script, or need `watch`/`self-update`. Reach for the **MCP server** when an AI agent is authoring code and needs structured, serialized, error-safe tool calls. The decision matrix below summarizes the trade-offs, followed by the failure modes beginners hit most often.

| Concern | CLI | MCP Server |
|---------|-----|------------|
| Input format | Flags (`--field k:v`) | JSON object (`{"name","type"}`) |
| Concurrency | One process per command | Serialized single future chain |
| Failure surface | Non-zero exit + stderr | `isError: true` text result |
| Unique capabilities | `watch`, `self-update` | `migrate_v3` as a first-class tool |
| Best for | Humans, CI scripts | AI agents, programmatic tools |

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `Type not found` on build | Parent created before child | Create dependency entities first, then the parent |
| Wrong nested prefix | Used `$` for a sealed type | Use `$$` for polymorphic, `$` for concrete |
| Stale/corrupt `.zorphy.dart` | Output out of sync with source | `zorphy doctor` (delete + regenerate) or `zorphy build --clean` |
| `Intent scaffolds require an explicit replaySafe` | Missing replay decision | Pass `--replay-safe` / `--no-replay-safe` (CLI) or `replaySafe` (MCP) |
| `Union scaffolds require at least one --variant` | Union with no variants | Add `--variant Name:field:type` / `variants` |

Sources: [CLI_QUICK_REFERENCE.md](CLI_QUICK_REFERENCE.md#L103-L130), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L142-L175), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L634-L645)

## Where to Go Next

You now have both scaffolding front-ends in your toolkit. To understand *which* archetype fits your domain model, continue to [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent). To see how the CLI and MCP internals are built — request serialization, template generation, and project diagnostics in depth — jump ahead to [CLI Commands, Template Generation, and Project Diagnostics](19-cli-commands-template-generation-and-project-diagnostics) and [Model Context Protocol Server Architecture and Request Serialization](20-model-context-protocol-server-architecture-and-request-serialization). When you are ready to bring an existing Freezed or v2 codebase along, the next step in this track is [Migrating from Freezed and Upgrading from Zorphy v2 to v3](5-migrating-from-freezed-and-upgrading-from-zorphy-v2-to-v3).