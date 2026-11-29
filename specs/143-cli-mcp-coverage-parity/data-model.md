# Data Model: CLI/MCP Tool Coverage Parity

## Tool catalog

The server's advertised tool list. One row per tool; the catalog test (FR-002) fails if a
row has no test.

| Tool | Mirrors CLI | Arguments | Result |
|---|---|---|---|
| `create_entity` | `create` | `name`, `fields[]`, `sealed`, `extends`, `explicitSubTypes` | path + field count |
| `new_entity` | `new` | `name` | path |
| `create_enum` | `enum` | `name`, `values[]` | path + values |
| `add_field` | `add-field` | `name`, `fields[]` | updated source |
| `list_entities` | `list` | — | entities + enums |
| `build` | `build` | — | success or the generator's complaint |
| `create_entity_from_json` | `from-json` | `path` (JSON file) | path + field count |
| `validate` | `validate` | — | problems, or "no problems" |
| `doctor` | `doctor` | — | environment report |

Excluded by FR-007: `watch`, `self-update`.

## Scratch project

The throwaway directory each test scaffolds into.

- **Fields**: `root` (temp dir), `pubspec.yaml` (name + sdk constraint).
- **Invariants**: deleted on teardown; never the repository checkout; the server's cwd is
  this root, so all relative writes land here.

## Tool result

- **Fields**: `content[0].text` (human-readable), optional `error` (absent on success).
- **Invariants**: exactly one text block; a failure names the problem and never leaves a
  half-written entity behind (the create path writes the file only after the source is
  fully built).

## State transitions

```
no project ──create_entity──▶ entity file ──add_field──▶ entity file (+field)
           ──build──────▶ generated part beside the entity
           ──validate───▶ problem list (empty when clean)
```