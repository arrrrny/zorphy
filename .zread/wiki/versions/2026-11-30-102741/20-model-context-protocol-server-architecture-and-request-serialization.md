The Zorphy MCP server is the AI-agent face of the toolkit: a single-file, line-delimited JSON-RPC 2.0 process on stdio that exposes ten scaffolding and project-health tools, and deliberately contains **no Dart source emitter of its own**. Every byte of generated code comes from the same `code_builder` pipeline the CLI uses, which means the server is best understood as a *transport and argument-decoding shell* wrapped around `EntityCreator` and the project services. This page dissects that shell: its process model, the request-serialization mechanism that makes concurrent tool calls safe, the dispatch and envelope contracts, and the argument normalization layer that keeps MCP object-form inputs behaviourally identical to CLI string-form flags.

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L1-L10), [zorphy_mcp_server.dart](zorphy/bin/zorphy_mcp_server.dart#L1-L10)

## Process Model and Packaging

The executable is a two-line shim. `bin/zorphy_mcp_server.dart` exists only to keep the implementation inside `lib/src/mcp`, where the v3 tool schemas and `code_builder`-backed handlers remain unit-testable without spawning a process; `main` is a direct alias to the library entry point. The `pubspec.yaml` `executables` map registers that shim as `zorphy_mcp_server`, which is what `dart pub global activate zorphy` and `dart run zorphy:zorphy_mcp_server` resolve to, and the release script compiles the same entry point to a standalone `zorphy_mcp_server-<platform>` binary via `dart compile exe`.

```mermaid
flowchart LR
    A["MCP client<br/>(editor / agent runtime)"] -->|"stdio: line-delimited<br/>JSON-RPC 2.0"| B["bin/zorphy_mcp_server.dart<br/>thin shim"]
    B --> C["lib/src/mcp<br/>zorphy_mcp_server.dart"]
    C --> D["EntityCreator<br/>(code_builder)"]
    C --> E["ProjectValidator"]
    C --> F["DoctorService"]
    C --> G["MigrateV3Runner"]
    C --> H["dart run build_runner<br/>(subprocess)"]
    D --> I["lib/src/domain/entities/<br/>&lt;snake&gt;.dart"]
```

Startup is intentionally minimal: `--version` prints `Zorphy MCP Server v3.0.0` and returns before any resource is touched, otherwise the process awaits the `SharedResources` singleton, writes a single `starting...` line to **stderr** (stdout is reserved exclusively for protocol frames), and installs the stdin listener. `SharedResources` is a guarded async singleton with an `_initializing` mutex flag and a 100 ms spin-wait, retained for lifecycle compatibility with the pre-v3 server rather than because the server holds heavyweight state.

Sources: [zorphy_mcp_server.dart](zorphy/bin/zorphy_mcp_server.dart#L1-L10), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L25-L56), [pubspec.yaml](zorphy/pubspec.yaml#L40-L43), [build-binaries.sh](scripts/build-binaries.sh#L57-L75)

## Transport: Line-Delimited JSON-RPC on stdio

There is no framing header, no Content-Length prefix, and no socket. The transport is `stdin.transform(utf8.decoder).transform(const LineSplitter())`, so **one JSON-RPC message per line** in, **one JSON-encoded response per line** out. Blank lines are skipped. A response is written only when the request carried a non-null `id`, which is what makes notifications (such as `notifications/initialized`) legal: the handler returns an empty map and nothing is emitted.

| Concern | Mechanism | Location |
|---|---|---|
| Inbound framing | `LineSplitter` over UTF-8 decoded stdin | `main` |
| Outbound framing | single `jsonEncode` + `writeln` per response | `_processLine` |
| Notification handling | write only when `id != null` | `_processLine` |
| Diagnostics channel | stderr (`Error: …\n<stack>`) | `_processLine` |
| Protocol version | `2024-11-05` advertised at `initialize` | `_handleRequest` |

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L49-L91), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L100-L108)

## Request Serialization: One Future Chain

The single most consequential design decision in the server is that **request handling is serialized through a future chain**. The stdio listener fires an async callback per input line; without serialization, a second `tools/call` begins executing while the first is suspended inside file I/O. Because most tools read-modify-write real library files, that interleaving is a correctness bug, not a performance nuance: `migrate_v3` could read a file, an `add_field` could insert a getter into it, and the migration would then write back a version that silently drops the new getter. Chaining every request onto one `Future<void>` queue makes each tool call atomic with respect to the library files it touches.

```mermaid
sequenceDiagram
    participant C as Client
    participant L as LineSplitter listener
    participant Q as queue (Future chain)
    participant T as Tool handler
    C->>L: line 1: tools/call create_entity
    L->>Q: queue = value.then(_processLine)
    Q->>T: decode → dispatch → await file I/O
    C->>L: line 2: tools/call add_field
    L->>Q: queue = queue.then(_processLine)
    Note over Q: line 2 waits for line 1 to settle
    T-->>C: response 1 (stdout)
    Q->>T: line 2 runs, now atomic
    T-->>C: response 2 (stdout)
```

Two properties follow from this shape. First, ordering is FIFO and total, so a client that pipelines several calls gets responses in request order without any client-side coordination. Second, the chain is **resilient rather than fail-fast**: `_processLine` wraps decoding and handling in a `try/catch` that reports the failure as a JSON-RPC `-32603` internal error and does not rethrow, so a malformed line cannot poison the queue for subsequent requests. **However**, if JSON decoding itself fails, `_processLine` has not yet assigned `id`, so its catch block writes no response at all — a client waiting for the documented `-32603` response can wait until its timeout. The trade-off is head-of-line blocking — a slow `build` delays every queued call behind it — which is the correct preference for a single-user, single-project stdio server whose tools mutate shared files.

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L58-L91)

## Dispatch and the JSON-RPC Envelope

`_handleRequest` is a flat `switch` over four methods, and it is the entire protocol surface. `initialize` returns the protocol version, `serverInfo` (`name: zorphy`, `version: 3.0.0`), and an empty `tools` capability object; `notifications/initialized` is accepted and produces no output; `tools/list` returns the static catalog; `tools/call` extracts `params.name` and `params.arguments` and delegates. Anything else yields `-32601 Method not found`. Three small constructors — `_success`, `_error`, `_text` — are the only places envelopes are built, which is why the wire shape cannot drift between handlers.

Note the asymmetry in error reporting that the envelope encodes. **Protocol-level** failures (unknown method, decode crash) travel in the JSON-RPC `error` object. **Tool-level** failures never do: `_callTool` catches everything and returns a normal `result` whose single content item is text beginning `Error: `, with `isError: true`. A tool failure is therefore a successful RPC carrying a failed tool result, and the connection stays open — the contract clients rely on to distinguish "your entity name was invalid" from "the server died".

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L93-L118), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L526-L542), [tool-catalog.md](specs/143-cli-mcp-coverage-parity/contracts/tool-catalog.md#L1-L30)

## The Tool Catalog

`tools/list` is a hardcoded `List<Map<String, dynamic>>` of JSON Schema objects — no reflection, no annotation scanning — so the advertised surface is exactly what the source says it is. Nine of the ten tools mirror a CLI command; `create_entity` is the full-fidelity scaffold entry point, and the remainder cover enums, field accretion, discovery, migration, JSON-driven scaffolding, and project health.

| Tool | Required arguments | Optional arguments | Delegates to |
|---|---|---|---|
| `create_entity` | `name`, `archetype` | `principalKey`, `replaySafe`, `fields[]`, `variants[]`, `extends`, `outputDir`, `dryRun` | `EntityCreator.create` |
| `create_enum` | `name`, `values[]` | `outputDir` | `EntityCreator.createEnum` |
| `add_field` | `name`, `fields[]` | `outputDir` | `EntityCreator.addFields` |
| `new_entity` | `name` | `fields[]`, `outputDir` | `EntityCreator.create` (entity, `principalKey: id`) |
| `create_entity_from_json` | `path` | — | reads JSON, then `_createEntity` |
| `list_entities` | — | `directory` (default `lib/src/domain/entities`) | `analyzer.parseString` |
| `migrate_v3` | `path` | `apply` (default `false`) | `MigrateV3Runner.run` |
| `build` | — | — | `dart run build_runner build` |
| `validate` | — | `directory` (default `.`) | `ProjectValidator.validate` |
| `doctor` | — | `directory` (default `.`) | `DoctorService.run(dryRun: true)` |

The `archetype` argument is a closed enum — `entity`, `value`, `union`, `state`, `intent` — decoded with `ZorphyArchetype.values.byName`, so an unknown archetype fails at decode time rather than producing a malformed scaffold. `doctor` is hardcoded to `dryRun: true`: the MCP surface can *report* stale generated files but never deletes or regenerates them, which keeps a read-mostly diagnostic tool from destroying output an agent did not create.

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L120-L283), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L285-L315), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L634-L645), [archetype.dart](zorphy/lib/src/archetype.dart#L1-L2)

## Deliberate Exclusions

Two CLI commands are intentionally absent, and the reason is recorded in the library doc comment at the top of the server source: `watch` is a blocking file-watch loop that never returns a result, and `self-update` replaces the running binary mid-session. Both would violate the request/response contract the transport depends on. This exclusion is not merely documented — it is *tested*, and the test asserts three separate things: that neither name appears in `tools/list`, that every advertised tool is referenced by at least one test under `test/cli`, and that the exclusion rationale text actually appears in the server source. That third assertion is the interesting one: it converts a code comment into an enforced artifact, so the "why" cannot be deleted without failing CI.

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L1-L10), [mcp_tool_catalog_test.dart](zorphy/test/cli/mcp_tool_catalog_test.dart#L12-L66)

## Argument Decoding and Normalization

The decoding layer is where MCP's object-form arguments are reconciled with the CLI's string-form flags, and it exists because the two surfaces must be *parity-equivalent* rather than merely similar. `create_entity` accepts fields either as objects (`{"name": "title", "type": "String"}`) or, for union variants, as compact strings (`"Variant:field:type"`). Object-form fields pass through `_decodeField`, which detects a trailing `?` on the type and sets `nullable` explicitly — necessary because `FieldNormalizer` strips the `?` from the type but never sets the flag, so without this step `Selected:note:String?` and `{"name":"note","type":"String?"}` would produce different optional parameters. **However**, `_decodeField` does not set `isExternal` for object-form fields, so `{"name":"url","type":"!WebUri?"}` differs from the CLI form `url:!WebUri?`: after normalization, import resolution can add `../enums/index.dart`, which can make the generated file fail analysis. Treat object-form and string-form external types as non-equivalent until `_decodeField` preserves the external marker.

String-form variant fields are split by `_splitFields`, a depth-aware splitter that increments on `<` and decrements on `>` and only breaks on **depth-0 commas**. This is what keeps a generic argument list such as `Map<String, int>` intact while still yielding two fields from `V:a:String,b:Int`, and it is a deliberate mirror of the CLI's own `_CreateCommand._parseFields` — the comment names the "string-variant asymmetry finding" that motivated it. Downstream, both forms converge on `FieldDefinition`, whose `parse` factory additionally understands `name:!type` (external types, no `$` prefix and no import resolution) and `name:type:json=<wireName>` (wire names for Dart-reserved keywords).

| Input form | Example | Decoded by | Preserved nuance |
|---|---|---|---|
| Object field | `{"name":"email","type":"String?"}` | `_decodeField` | trailing `?` → `nullable: true` |
| String field (variant) | `cardNumber:String` | `_splitFields` + `FieldDefinition.parse` | depth-0 comma splitting |
| External type | `url:!WebUri?` | `FieldDefinition.parse` | `isExternal`, no `$` prefix |
| Wire rename | `in_:String:json=in` | `FieldDefinition.parse` | `jsonName` → `@JsonKey` |
| Variant object | `{"name":"Card","fields":[…]}` | `_variantDefinitions` | nested field list |

Two defaults deserve attention because they encode product decisions rather than mechanics. `_newEntity` substitutes a single `id: String` field when none is supplied, so the quick path yields a usable entity instead of an empty shell. `_createEntityFromJson` injects `archetype: 'entity'` before delegating, because the tool schema requires only `path` — without the default, a description lacking `archetype` would surface a raw `Null is not a subtype of String` cast error instead of a scaffold.

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L457-L524), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L544-L591), [entity_config.dart](zorphy/lib/src/cli/models/entity_config.dart#L196-L284), [mcp_parity_tools_test.dart](zorphy/test/cli/mcp_parity_tools_test.dart#L1-L5)

## Delegation: No Emitter in the Server

Every handler is a thin adapter. `_createEntity` builds an `EntityConfig` and awaits `EntityCreator(...).create(...)`; the creator normalizes fields, resolves imports, asks `EntityTemplateGenerator` for source, computes the package-relative output dir by walking ancestors for a `pubspec.yaml`, and writes `lib/src/domain/entities/<snake>/<snake>.dart` unless `dryRun` is set. Validation of archetype preconditions lives in that shared layer, not in the server: an `intent` without an explicit `replaySafe` throws, an `entity` with a non-identifier `principalKey` throws, and a `union` with no variants — or with a variant colliding with the root name or a reserved factory name — throws. Because the checks are in `EntityCreator`, the CLI and MCP surfaces reject the same inputs with the same messages.

The non-scaffolding tools are equally thin. `list_entities` walks a directory with the analyzer, skips `.g.dart` / `.zorphy.dart` / `.freezed.dart` artifacts, and reports declarations whose metadata matches one of the five v3 archetype annotations. `migrate_v3` calls the same `MigrateV3Runner` the `migrate_v3` executable uses, and surfaces a non-zero exit code as a tool error. `build` spawns `dart run build_runner build` as a subprocess and — importantly — keeps only the **last five** non-empty output lines, because build_runner puts the actionable diagnostic at the end. `validate` and `doctor` construct `ProjectValidator` and `DoctorService` directly with `sourceDirs: ['lib']`.

Sources: [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L27-L137), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L257-L300), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L395-L455), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L593-L632), [migrate_v3_runner.dart](zorphy/lib/src/migration/migrate_v3_runner.dart#L15-L35)

## Failure Contract and Result Text

Because tools return text rather than structured JSON, the human-readable string *is* the contract, and each handler formats it deliberately. Success strings carry the class name, a `Path:` line, and a field count, so an agent can chain a follow-up `add_field` without guessing the filesystem layout; a dry run swaps the verb to `Would create` and is labelled a preview so a client does not proceed as though the file exists. Failures strip the runtime's own class-name prefix via a single regex — `^(Bad state|Exception|StateError|ArgumentError|Invalid argument\(s\)): ` — so the message names the *problem* rather than the Dart class that carried it. `add_field` on a missing entity appends `(entity: <name>)`, and `validate` emits one `- [severity] message (path)` line per finding.

| Situation | Wire shape | Text body |
|---|---|---|
| Success | `result.content[0].text` | `Created entity: … / Path: … / Fields: n` |
| Dry run | `result.content[0].text` | `Would create …` |
| Tool failure | `result` + `isError: true` | `Error: <message with prefix stripped>` |
| Unknown tool | `result` + `isError: true` | `Error: Unknown tool: <name>` |
| Unknown method | `error.code = -32601` | `Method not found: <method>` |
| Decode/handler crash | `error.code = -32603` | `Internal error: <error>` |

Sources: [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L316-L393), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L526-L542), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L599-L612), [tool-catalog.md](specs/143-cli-mcp-coverage-parity/contracts/tool-catalog.md#L30-L42)

## Verifying the Server as a Client Sees It

The test strategy treats the server as a black box. `test/support/mcp_harness.dart` spawns the real `bin/zorphy_mcp_server.dart` with a throwaway project as its working directory and speaks line-delimited JSON-RPC over stdio — the identical path an editor or agent runtime takes. Two spawn details are load-bearing and documented in the harness: the script path must be **absolute** (a relative `bin/…` does not exist inside the scratch project and the call hangs until timeout), and `--packages` must point at the zorphy package config so `package:` resolution works from a foreign directory. Centralizing the spawn in one helper is what prevents a client-visible regression from hiding behind a per-suite copy.

The suites then cover the surface systematically: `mcp_tools_test.dart` closes `create_enum`, `add_field`, `migrate_v3` (asserting a dry run leaves the file byte-identical and `apply` removes `@Zorphy(`), plus the shared failure contract; `mcp_parity_tools_test.dart` proves each CLI twin, including a real `build_runner` run that leaves a sibling artifact beside the entity; `mcp_tool_catalog_test.dart` enforces the catalog invariants; and `v3_cli_and_mcp_e2e_test.dart` asserts CLI and MCP scaffolds are identical and both survive the generator.

Sources: [mcp_harness.dart](zorphy/test/support/mcp_harness.dart#L1-L42), [mcp_harness.dart](zorphy/test/support/mcp_harness.dart#L49-L86), [mcp_tools_test.dart](zorphy/test/cli/mcp_tools_test.dart#L1-L11), [mcp_parity_tools_test.dart](zorphy/test/cli/mcp_parity_tools_test.dart#L103-L147)

## A Caution on Documentation Drift

One verifiable inconsistency is worth flagging for anyone wiring up a client from prose rather than from `tools/list`. The package README's MCP section still documents a **pre-v3 tool surface**: snake_case arguments (`output_dir`, `explicit_subtypes`), a `generateJson`/`sealed` options block, and tools named `generate_entity_code`, `build_entities`, `analyze_entity`, and `create_sealed_hierarchy`. None of those exist in the v3 catalog, which uses camelCase arguments (`outputDir`, `principalKey`, `replaySafe`) and the ten tools tabulated above. The root `SKILL.md` is closer to reality but also understates the catalog, naming only `create_entity`, `list_entities`, and `migrate_v3`. Treat `_getTools()` in the server source, or a live `tools/list` call, as the single source of truth.

Sources: [README.md](zorphy/README.md#L358-L400), [README.md](zorphy/README.md#L419-L480), [SKILL.md](zorphy/SKILL.md#L40-L58), [zorphy_mcp_server.dart](zorphy/lib/src/mcp/zorphy_mcp_server.dart#L120-L283)

## Where to Go Next

The server is a client of the layers documented elsewhere in this catalog. For the code that actually produces the scaffold text, continue to [Extensible Emission via the Typed Plugin System](21-extensible-emission-via-the-typed-plugin-system) and [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition); for the codemod that `migrate_v3` invokes, see [The V2-to-V3 AST Codemod and Part Directive Cleanup](24-the-v2-to-v3-ast-codemod-and-part-directive-cleanup); for the CLI commands whose behaviour the tools mirror, see [CLI Commands, Template Generation, and Project Diagnostics](19-cli-commands-template-generation-and-project-diagnostics). The archetype vocabulary accepted by `create_entity` — and the replay-safety flag demanded of intents — is introduced in [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent), while the black-box harness described above is placed in the wider quality strategy in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).