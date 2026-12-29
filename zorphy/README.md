# Zorphy

**A zero-preset Dart code generator: declare what a class *is*, get an immutable
class, a nested patch, a boundary-safe wire codec and a reflection-free
descriptor.**

Zorphy 3 is built on five archetypes. A class carries exactly one, and the
generator derives its whole surface from that single declaration — there is no
`preset:` argument, no `generate*` toggle, and no second annotation site to keep
in sync.

Part of the Zorphy 3 line (`zorphy_annotation`, `zorphy`, `zorphy_migrator`),
version-locked and shipped together. The docs site is
[zuraffa.com/zorphy](https://zuraffa.com/zorphy/); the architecture and hard
constraints are in [`../AGENTS.md`](../AGENTS.md).

## Install

```yaml
dependencies:
  zorphy_annotation: ^3.11.8

dev_dependencies:
  zorphy: ^3.11.8
  build_runner: ^2.17.2
```

The CLI and the MCP server ship in the same package:

```bash
dart pub global activate zorphy
```

Requires Dart `>=3.13.0` and analyzer `^14.0.0` (the analyzer 13.x leg is
retired).

## Archetypes

A class is annotated with exactly one archetype that names what it IS.

| Archetype | Use it for |
| --- | --- |
| `@ZorphyEntity(principalKey: #id)` | an aggregate root or event with its own identity |
| `@ZorphyValue()` | an immutable value object with no identity |
| `@ZorphyUnion()` | a closed discriminated union of sibling variants |
| `@ZorphyState()` | a state node in a sealed state hierarchy |
| `@ZorphyIntent(replaySafe: true)` | a replay-safe command / intent envelope |

Declarations are `abstract class $<Name>`; the generator emits the concrete
`<Name>` with the `$` dropped.

Declaring an entity — the generated class drops the `$` prefix:

```dart @example example/lib/main.dart#entity
@ZorphyEntity(principalKey: #id)
abstract class $Task {
  String get id;
  String get title;
  bool get done;
}
```

A value object has no identity:

```dart @example example/lib/v3_archetypes/v3_archetypes.dart#value
@ZorphyValue()
abstract class $Greeting {
  String get message;
}
```

A union is a closed hierarchy with redirecting factories:

```dart @example example/lib/v3_archetypes/v3_archetypes.dart#union
@ZorphyUnion()
abstract class $AsyncStatus {
  factory $AsyncStatus.loading() = $Loading;
  factory $AsyncStatus.ready(String value) = $Ready;
}

@ZorphyValue()
class $Loading implements $AsyncStatus {
  const $Loading();
}

@ZorphyValue()
class $Ready implements $AsyncStatus {
  final String value;

  const $Ready(this.value);
}
```

Type parameters are carried through the generated surface:

```dart @example example/lib/v3_archetypes/v3_archetypes.dart#generic
@ZorphyUnion()
abstract class $AsyncSlice<T> {
  String get source;
}

@ZorphyValue()
abstract class $SliceData<T> implements $AsyncSlice<T> {
  T get value;
}

@ZorphyValue()
abstract class $SliceLoading<T> implements $AsyncSlice<T> {}
```

## The generated surface

Every archetype gets the same unconditional surface.

| Surface | Types | What it gives you |
| --- | --- | --- |
| Immutable class | `<Name>` from `abstract class $<Name>` | `copyWith`, `==`, `hashCode`, `toString`, `fromTrusted` |
| Patches | `<Name>Patch` implements `ZorphyPatch<Name>` (a hierarchy leaf's patch extends the root patch) | `diff` / `apply`, `compose` / `invert`, `changedPaths` (a changed nested object is a whole-value `PatchValue.set`, not a leaf sub-patch) |
| Wire codecs | `toWire()`, `fromWire()` → `ZorphyBoundaryResult<T>` | decode at a trust boundary without leaking a raw `TypeError` |
| Descriptor | `<Name>.descriptor` → `ZorphyEntityDescriptor<Name>` | principal key, fields, indexes, `diff`, `applyPatch`, wire seams — no reflection |
| Filters and sorts | `<Name>Fields` (`ZorphyField<E, T>`) | typed predicates, `asc()` / `desc()` |
| Unions | sealed base + redirecting factories | exhaustive Dart 3 `switch` |

## Build configuration

Each annotated library gets **one colocated part beside it**, named after the
library and declared by you:

```dart
// lib/task.dart
part 'task.zorphy.dart';
```

The builder writes the `part of '<library>.dart';` line inside the generated
file, but it does not add the matching `part` directive to your library.
Without it the generated declarations are not part of the library and analysis
fails.

Zorphy claims `.zorphy.dart` exclusively, so `source_gen|combining_builder`
(and `json_serializable`, `built_value`, `riverpod`, `freezed` behind it) owns
`.g.dart` in the same library with no conflicting outputs. A library that
declares both Zorphy archetypes and `@JsonSerializable` classes declares both
part directives.

`build.yaml` enables the builder for a consumer:

```yaml
targets:
  $default:
    builders:
      zorphy:zorphy:
        enabled: true
```

## CLI

`zorphy` scaffolds the same declarations the annotations express.

```bash
# An entity with fields, a composite principal key and declared indexes
zorphy create -n Listing \
  --principal-key sellerId,sku \
  --field sellerId:String --field sku:String \
  --index sellerId,channel --index sellerId,sku:unique

# Other archetypes
zorphy create -n Money --archetype value --field minorUnits:int
zorphy create -n Result --archetype union \
  --variant "Ok:value:String" --variant "Err:message:String"
zorphy create -n Mode --archetype state
zorphy create -n Save --archetype intent --replay-safe

# Grow and inspect
zorphy add-field -n Listing --field price:double
zorphy enum -n Status --value active --value inactive
zorphy list
zorphy validate
zorphy doctor

# Build
zorphy build          # once
zorphy watch          # rebuild on change
zorphy build --clean

# Keep the CLI current
zorphy self-update
```

The full command set is `create`, `new`, `enum`, `add-field`, `list`, `build`,
`watch`, `from-json`, `validate`, `doctor` and `self-update`. Run
`zorphy <command> --help` for every flag.

## Contract-test builder (opt-in)

`zorphy_contract_test` emits a real, mutation-ready contract suite beside every
archetype library: `test/contracts/<library>_zorphy_contract_test.dart`. It is
`auto_apply: none`, so a consumer opts in explicitly:

```yaml
targets:
  $default:
    builders:
      zorphy:zorphy_contract_test:
        enabled: true
        options:
          type_overrides:
            CompositeAbortFailure.failures: AppFailure
```

The suite pins structural equality, `hashCode`, `copyWith` isolation (nullable
clearing included), `toWire` / `fromWire` round-trips, `BoundaryErr` paths and
every `resolvePath` JSON pointer. It asserts against the generated classes, so
the `.zorphy.dart` part must be built first. `type_overrides` is the declared
escape hatch for a field whose type cannot be resolved during the build (keys
are `<ConcreteClassName>.<field>` or a bare field name).

## MCP server

The same surface is exposed over the Model Context Protocol for agents:

```bash
dart pub global activate zorphy   # once
dart pub global run zorphy:zorphy_mcp_server
```

Tools: `create_entity`, `create_enum`, `add_field`, `list_entities`,
`migrate_v3`, `new_entity`, `create_entity_from_json`, `build`, `validate` and
`doctor`. `watch` and `self-update` are deliberately absent: a blocking watch
loop never returns a result, and self-update would replace the running binary
mid-session. The MCP server runs from the Dart entry point
(`dart run zorphy:zorphy_mcp_server`); there is no separate build script.

## Migrating v2 → v3

Zorphy 3.0.0 drops every preset (`ZorphyPreset`) and every `generate*` boolean
toggle. Run the bundled codemod to upgrade an existing v2 codebase:

```bash
# preview the changes (dry-run is the default)
dart run zorphy:migrate_v3 lib/

# rewrite in place, then regenerate
dart run zorphy:migrate_v3 lib/ --apply
dart run build_runner build
```

The codemod rewrites, per file:

| v2 | v3 |
|---|---|
| `@Zorphy(...)` on a class with an `id` field | `@ZorphyEntity(principalKey: #id)` |
| `@Zorphy(...)` on a class without `id` | `@ZorphyValue()` |
| `@Zorphy2(...)` | same as `@Zorphy` (`@ZorphyEntity` / `@ZorphyValue`) |
| `@ZorphySealed(...)` | `@ZorphyUnion(...)` |
| `x.fromJson(map)` | `x.fromWire(map)` + `// TODO(trust-boundary): handle BoundaryErr` |
| `x.toJson()` | `x.toWire()` |

Every `preset:` and `generate*` argument is stripped. The codemod edits only
the matched annotation and call spans, so comments, formatting and unrelated
code are preserved. Run it over the whole tree so it can see annotations
declared in a different file from the call site.

A v2 → v3 migration of a freezed or `@ExchangeableObject` codebase is
[`zorphy_migrator`](../zorphy_migrator/)'s job:

```bash
dart pub global activate zorphy_migrator
zorphy_migrator migrate lib/ --dry-run
zorphy_migrator migrate lib/ --apply --report MIGRATION.md
```

## Troubleshooting

### Type not found after upgrading

1. Run `dart run build_runner build` (or `zorphy build`) so the colocated part
   is regenerated. build_runner 2.17 removed `--delete-conflicting-outputs`;
   passing it only warns.
2. Check the `part` directive names the right file: `part 'task.zorphy.dart';`.
   A `part 'task.g.dart';` belongs to another generator.
3. Confirm the import is
   `package:zorphy_annotation/zorphy_annotation.dart`, not the generator
   package.

### A `_br_` directory or a `part of` chain appears

That layout is the pre-release v3 draft, retired before 3.0. An older
generator is writing it — check the resolved `zorphy` version is `^3.0.0`.

### Generic type mismatch

Type parameter names must match between parent and child:
`$B<T> implements $A<T>` is correct, `$B<T2> implements $A<T1>` is not.

### Build order or "missing" subtypes

Build order is derived from the `implements $Base` graph. If a subtype the
generator cannot see is meant to belong to a hierarchy, declare it with
`explicitSubTypes`; otherwise ensure it imports the same library so it is in the
same-package closure. `ZorphyUnion` takes only `discriminator` — a union's
variants are discovered from the same-library sealed declarations, so do not
pass `explicitSubTypes` on a union.

## Documentation and resources

- [Docs site](https://zuraffa.com/zorphy/) — guides, examples and the zread wiki
- [pub.dev](https://pub.dev/packages/zorphy)
- [GitHub](https://github.com/arrrrny/zorphy) — source and issue tracker
- [`example/`](example/) — complete working examples, including the snippets
  validated above

## License

MIT.
