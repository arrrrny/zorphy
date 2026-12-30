---
title: CLI Reference
---

The `zorphy` CLI ships in the `zorphy` package and scaffolds the same
declarations the annotations express — for cases where writing them by hand is
the slow path. Activate it once:

```bash
dart pub global activate zorphy
zorphy --help
```

## Scaffolding

| Command | Purpose |
| --- | --- |
| `zorphy create` | Create an archetype with fields: `zorphy create -n Product --field name:String --field price:double` |
| `zorphy new` | Alias/alternate creation path for a new entity |
| `zorphy enum` | Generate an enum with optional wire names: `zorphy enum ...` |
| `zorphy add-field` | Grow an existing declaration with more fields |
| `zorphy from-json` | Scaffold from a JSON shape |

`zorphy create` also takes `--archetype` (`entity` / `value` / `union` / `state` /
`intent`) and `--variant` for union members, e.g.:

```bash
zorphy create -n Money --archetype value --field minorUnits:int
zorphy create -n Result --archetype union \
  --variant "Ok:value:String" --variant "Err:message:String"
```

## Build and inspection

| Command | Purpose |
| --- | --- |
| `zorphy build` | Generate the colocated `.zorphy.dart` parts |
| `zorphy watch` | Regenerate on source changes |
| `zorphy list` | List the archetypes in a project |
| `zorphy validate` | Check a project for common issues |
| `zorphy doctor` | Health check (toolchain, config, generated parts) |
| `zorphy self-update` | Update the CLI to the latest release |

## Typical flow

```bash
zorphy create -n Product --field name:String --field price:double
# add the part directive + build_runner config to the library
zorphy build
zorphy validate
```

## MCP surface

The same operations are exposed over the Model Context Protocol by
`zorphy_mcp_server` as the tools `create_entity`, `create_enum`, `new_entity`,
`add_field`, `list_entities`, `create_entity_from_json`, `build`, `validate`
and `doctor` — so an agent can scaffold and build a human would otherwise do by
hand. See the [MCP Server](/guides/mcp-server/) guide.