# TDD Cycle Log — 1457: unify the 3 JSON-to-Entity implementations on one shared engine

Scope: the `zorphy/lib/**` files this PR changes/adds and the behaviors each adds
or changes, with the RED record (the failing command + output) and the GREEN
that followed. The PR changes 7 lib files:

| lib file | behavior added/changed | cycle |
|---|---|---|
| `zorphy/lib/src/json_to_entity/engine.dart` (new) | shared inference: typed `List<T>`, ISO-8601 gate before `DateTime.tryParse`, `null` → `Object?`, camelCase + keyword-escaped names with `@ZorphyField(wireName:)`, `prefixNested` both directions, typed `NonObjectJsonException` | 1 |
| `zorphy/lib/src/json_to_entity/from_json_pipeline.dart` (new) | infer → generate nested-before-root, abort before the root on any failure (#1389) | 1 |
| `zorphy/lib/json_to_entity.dart` | `JsonToEntity` facade rewired onto the engine (was `dynamic?`/lenient-date) | 1 |
| `zorphy/lib/src/cli/commands/entity_commands.dart` | `FromJsonCommand` rewired onto the pipeline (flags/output/exit codes preserved; private infer helpers removed) | 1 |
| `zorphy/lib/src/mcp/zorphy_mcp_server/more_tools.dart` | `create_entity_from_json` sample mode via the pipeline (descriptor mode passthrough kept) | 1 |
| `zorphy/lib/src/mcp/zorphy_mcp_server/tools.dart` | `create_entity_from_json` schema (descriptor/sample documented; later gains the `prefixNested` flag) | 1, 2 |
| `zorphy/lib/src/mcp/zorphy_mcp_server.dart` | imports the pipeline | 1 |

## Cycle 1 — RED: the shared engine did not exist on the base tree

On the merge base (`5e1673c6`, before #1457) the new engine/pipeline tests cannot
run because the engine and pipeline do not exist. The pre-fix tree also showed the
lenient behaviors the new tests assert against (quoted from the PR's own red runs):

**RED evidence (commands run, output excerpted):**

- New engine/pipeline tests on the base tree (engine/pipeline absent):

```
$ dart test -j 2 test/json_to_entity/engine_test.dart test/json_to_entity/from_json_pipeline_test.dart → 00:00 +0 -2: Some tests failed.
  .../from_json_pipeline_test.dart:55:26: Error: Undefined name 'FromJsonPipeline'.
  .../from_json_pipeline_test.dart:71:26: Error: Undefined name 'FromJsonPipeline'.
```

- Pre-fix lenient behaviors (`dart test test/json_to_entity_test.dart` on the unfixed tree):

```
- a null value ... expected Object, actual dynamic
- an 8-digit numeric string ... expected String, actual DateTime
- CLI/parity: `List<dynamic> get scores` instead of `List<int>`;
  generated `String get first-name;` / `int get default;` (invalid verbatim keys);
  non-object root threw `type 'List<dynamic>' is not a subtype of Map<String, dynamic>`
  at entity_commands.dart:343
```

## Cycle 1 — GREEN: the unified engine, pipeline, facade, CLI and MCP

After `685bd056` the engine/pipeline exist and the tests compile and pass:

- `dart test -j 2 test/json_to_entity/engine_test.dart test/json_to_entity/from_json_pipeline_test.dart test/json_to_entity_test.dart` → `All tests passed!` (37)
- `dart test -j 2 test/cli/commands/entity_commands_test.dart test/cli/json_to_entity_parity_test.dart` → `All tests passed!` (36, incl. the CLI==library==MCP parity test)
- `dart test -j 2 test/mcp/zorphy_mcp_server_contract_test.dart test/mcp/zorphy_mcp_server_in_process_test.dart` → `All tests passed!` (13, incl. descriptor-mode passthrough and the confinement cases)

## Cycle 2 — RED: MCP sample mode cannot disable nested prefixing

`create_entity_from_json` sample mode hardcoded `prefixNested: true`
(`more_tools.dart`) and the tool schema exposed only `path` (`tools.dart`) — there
was no way to emit bare nested names (the CLI's `--no-prefix-nested` equivalent).
With the fix stashed, the paired test that calls the tool with `prefixNested: false`
still got the prefixed name:

**RED evidence (commands run, output excerpted):**

```
$ dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart --name "prefixNested false" → 00:00 +0 -1: Some tests failed.
  Expected: contains 'class $Address'
    Actual: ... /// PersonSampleAddress entity
              abstract class $PersonSampleAddress {
                $PersonSampleAddress get address;
```

## Cycle 2 — GREEN: the flag threads through to the engine

After `509edbe8` (`more_tools.dart` reads `prefixNested` from the tool arguments
defaulting true, `tools.dart` exposes it in the schema), both directions pass:

```
$ dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart --name "prefixNested"
00:00 +2: All tests passed!
```

The full `more_tools_test.dart` (incl. the confinement and process tests) stays
green: `All tests passed!` (8). The MCP contract/in-process suites stay green
(13) and the json_to_entity/cli areas stay green (37 / 36) — no regression from
the flag thread.

sliced: ran `more_tools_test.dart` (full), the json_to_entity area (3 files), the
cli area (2 files), the MCP subdir trio (3 files) and the MCP contract/in-process
pair (2 files) — one area per invocation, `-j 2`, ≤6 files each. The full-repo
suite is the merge gate's per the brief ("never the whole suite").