This page takes you from an empty Dart or Flutter package to a compiling, fully featured immutable class in five verifiable steps. By the end you will have installed the `zorphy` generator and the `zorphy_annotation` runtime, scaffolded your first archetype, run the build pipeline, and called the generated class — including its wire codec and patch system. The scope here is deliberately narrow: installation and first generation. For *which* archetype to pick, follow [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent); for the full CLI and MCP surface, see [Scaffolding with the Zorphy CLI and AI Agent MCP Server](4-scaffolding-with-the-zorphy-cli-and-ai-agent-mcp-server).

## Prerequisites

Zorphy 3.0 is a zero-preset generator: a class carries exactly **one** of five archetype annotations (`@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyState`, `@ZorphyIntent`) and no `preset:` or `generate*` toggles. The generator package pins its Dart SDK constraint to `>=3.12.0 <4.0.0`, so your project must run a Dart 3.12-or-newer SDK. The `zorphy` package also ships three executables — `zorphy` (the CLI), `zorphy_mcp_server` (the agent server), and `migrate_v3` (the v2→v3 codemod) — all declared in its manifest.

Sources: [pubspec.yaml](zorphy/pubspec.yaml#L1-L43), [README.md](README.md#L35-L42)

## Step 1 — Add the dependencies

Zorphy splits into two packages that move in lockstep: `zorphy_annotation` (the tiny runtime your code imports) and `zorphy` (the build-time generator). Add the annotation package under `dependencies` and the generator plus `build_runner` under `dev_dependencies`, then resolve. The `$`-prefixed declaration you write is the *input*; the concrete class is *output* — the generator drops the `$` prefix in the emitted code.

```yaml
# pubspec.yaml
dependencies:
  zorphy_annotation: ^3.0.0-dev.10

dev_dependencies:
  zorphy: ^3.0.0-dev.10
  build_runner: ^2.4.0
```

```bash
dart pub get
```

Sources: [README.md](README.md#L156-L167), [example/pubspec.yaml](zorphy/example/pubspec.yaml#L8-L19)

## Step 2 — Install the CLI (optional but recommended)

The `zorphy` CLI scaffolds archetype files, lists declarations, and wraps the build. Activating it globally puts `zorphy` (and the `zorphy_mcp_server`) on your `PATH`. This step is optional — everything the CLI does can be done by hand or through `dart run build_runner` — but it is the fastest path to a correct first file because the scaffold writes the `part` directive for you.

```bash
dart pub global activate zorphy
```

Sources: [README.md](README.md#L169-L173), [pubspec.yaml](zorphy/pubspec.yaml#L40-L43)

## Step 3 — Generate your first archetype class

The end-to-end path from install to a usable class is linear. Each arrow is a command you can run and verify; the diamond is the only decision point (which archetype), which is covered on its own page.

```mermaid
flowchart TD
    A["Add zorphy + zorphy_annotation<br/>to pubspec.yaml"] --> B["dart pub get"]
    B --> C["dart pub global activate zorphy<br/>(optional)"]
    C --> D["zorphy create -n User<br/>--field name:String --field age:int"]
    D --> E["dart run build_runner build"]
    E --> F["import the file, use User<br/>toWire / fromWire / UserPatch"]
```

### Option A — Scaffold with the CLI

The `create` command takes a mandatory `--name`/`-n`, an `--archetype` (defaulting to `entity`), a `--principal-key` (defaulting to `id`), and one or more `--field name:Type` pairs. Run it from your package root; the file lands under the default output directory `lib/src/domain/entities`, in a snake-case subfolder named after the class.

```bash
zorphy create -n User \
  --field name:String \
  --field age:int \
  --field email:String?
```

The scaffolded file already contains the auto-generated header, the annotation import, and a `part '<name>.g.dart';` directive pointing at the colocated generated file, followed by the abstract `$User` declaration. You do not add the `part` line yourself — the generator writes it.

```dart
// lib/src/domain/entities/user/user.dart  (scaffolded)
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'user.g.dart';

@ZorphyEntity(principalKey: #id)
abstract class $User {
  String get id;
  String get name;
  int get age;
  String? get email;
}
```

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L56-L144), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L27-L117), [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L33-L46), [entity_template_generator.dart](zorphy/lib/src/cli/generators/entity_template_generator.dart#L105-L106)

### Option B — Write it by hand

If you prefer to author the file directly, mirror the convention used throughout the repository's own examples: import the annotation package, declare a `part` directive, and annotate an abstract `$`-prefixed class with a single archetype. The example package's `main.dart` is the canonical minimal shape — one `@ZorphyEntity` aggregate root with a principal key.

```dart
// lib/main.dart  (hand-written, mirrors the repo example)
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'main.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Task {
  String get id;
  String get title;
  bool get done;
}
```

Sources: [main.dart](zorphy/example/lib/main.dart#L1-L17), [v3_archetypes.dart](zorphy/example/lib/v3_archetypes/v3_archetypes.dart#L1-L15), [intro.mdx](website/src/content/docs/guides/intro.md#L33-L41)

## Step 4 — Run the generator

Zorphy runs as a `build_runner` builder. The package's own `build.yaml` declares the builder with `auto_apply: dependents`, so in most projects it activates automatically once `zorphy` is a dependency — you do not have to wire it up. Run a single build to produce the colocated generated part beside your source file.

```bash
dart run build_runner build
```

Prefer the CLI? `zorphy build` shells out to the same `build_runner build` invocation, and `zorphy build --watch` (or `zorphy watch`) rebuilds on save. The builder emits two possible extensions — `.zorphy.dart` for existing libraries and `.g.dart` for fresh CLI/MCP scaffolds — both as plain source outputs colocated with the library, never under a separate mirror tree.

Sources: [README.md](README.md#L266-L282), [build.yaml](zorphy/build.yaml#L1-L34), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L379-L431)

## Step 5 — Use the generated class

The generated class drops the `$` prefix, so `$User` becomes `User` with a constructor, `==`/`hashCode`/`toString`, the wire codecs `toWire`/`fromWire`, and a companion `UserPatch`. The `fromWire` codec decodes untrusted data at a trust boundary and returns a `ZorphyBoundaryResult<User>` rather than leaking a raw `TypeError` — call `.getOrThrow()` when you have already validated the source, or inspect the result. The example's `main` is the smallest end-to-end consumer: build a `Task` via `fromTrusted`, round-trip it through `toWire`, and restore it with `fromWire`.

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  // Option A (CLI scaffold) generates User with name/age/email:
  final user = User(id: 'u1', name: 'Alice', age: 30);

  // Partial update: diff two instances, then apply the patch.
  final patch = UserPatch.diff(user, User(id: 'u1', name: 'Alice', age: 31));
  final older = patch.apply(user);

  // Wire codec: returns a ZorphyBoundaryResult<User>.
  final wire = user.toWire();
  final restored = User.fromWire(wire).getOrThrow();

  print('${restored.name} (${restored.age})');

  // Option B (hand-written) generates Task with id/title/done:
  final task = Task(id: 't1', title: 'Ship it', done: false);
  final taskPatch = TaskPatch.diff(task, Task(id: 't1', title: 'Ship it', done: true));
  final updatedTask = taskPatch.apply(task);
  final taskWire = task.toWire();
  final restoredTask = Task.fromWire(taskWire).getOrThrow();

  print('${restoredTask.title} (${restoredTask.done})');
}
```

Sources: [README.md](README.md#L200-L213), [main.dart](zorphy/example/lib/main.dart#L19-L28), [intro.mdx](website/src/content/docs/guides/intro.md#L43-L48)

## What the project looks like afterward

After scaffolding and building, a single archetype produces a source file you own and a generated part beside it. The generated file carries `// ignore_for_file:` headers; commit or ignore it per your team's convention, but never hand-edit it.

```
my_app/
├── pubspec.yaml                 # zorphy_annotation + zorphy + build_runner
├── build.yaml                   # optional: scopes/limits the builder
└── lib/
    └── src/
        └── domain/
            └── entities/
                └── user/
                    ├── user.dart  # your @ZorphyEntity declaration (source)
                    └── user.g.dart# generated: User, UserPatch, toWire/fromWire
```

Sources: [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L116-L121), [entity_config.dart](zorphy/lib/src/cli/models/entity_config.dart#L120-L140), [README.md](README.md#L306-L324)

## Choosing the right archetype flag

The CLI's `--archetype` flag maps one-to-one onto the five annotations. Pick `entity` for anything with its own identity; the others cover value objects, closed unions, state hierarchies, and replay-safe commands.

| `--archetype` | Annotation | Use it for | Required extra flag |
| --- | --- | --- | --- |
| `entity` (default) | `@ZorphyEntity(principalKey: #id)` | an aggregate/event root with its own identity | `--principal-key` (defaults to `id`) |
| `value` | `@ZorphyValue()` | an immutable value object with no identity | — |
| `union` | `@ZorphyUnion()` | a closed discriminated union of sibling variants | at least one `--variant 'Name:field:type'` |
| `state` | `@ZorphyState()` | a mutable/composed node in a sealed hierarchy | — |
| `intent` | `@ZorphyIntent(replaySafe: true)` | a replay-safe command/intent envelope | `--replay-safe` or `--no-replay-safe` |

Sources: [README.md](README.md#L216-L227), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L72-L99), [entity_creator.dart](zorphy/lib/src/cli/entity_creator.dart#L142-L156)

## Command cheat sheet

| Goal | Command |
| --- | --- |
| Scaffold an entity with fields | `zorphy create -n User --field name:String --field age:int` |
| Quick-create a simple entity | `zorphy new -n Product` |
| Build once | `dart run build_runner build` (or `zorphy build`) |
| Rebuild on change | `zorphy build --watch` (or `zorphy watch`) |
| List declarations in a directory | `zorphy list` |
| Diagnose stale generated files | `zorphy doctor --dry-run` |
| Preview a scaffold without writing | `zorphy create -n User --field name:String --dry-run` |

Sources: [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L27-L42), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L312-L411), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L738-L805), [README.md](README.md#L232-L247)

## Troubleshooting the first build

The three failures beginners hit most are all resolved by the same discipline: regenerate, remove stale 2.x artifacts, and confirm the annotation import.

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| "Type not found" for `User` | the generated part was never produced | run `dart run build_runner build` so the colocated part regenerates |
| Duplicate/leftover part errors | a stale 2.x `<file>.zorphy.dart` or hand-written `part` line remains | delete it, or run `dart run zorphy:migrate_v3 <path> --apply` |
| Missing annotation symbols | the annotation package is not imported | add `import 'package:zorphy_annotation/zorphy_annotation.dart';` |
| Generic type mismatch | parent/child type-parameter names differ | keep the same name (`$A<T>` implements `$B<T>`) |

Note on `--delete-conflicting-outputs`: build_runner 2.17 removed that flag and only warns about it, so prefer a plain `dart run build_runner build` and let `zorphy doctor` clean stale outputs instead.

Sources: [README.md](README.md#L355-L390), [zorphy_cli.dart](zorphy/bin/zorphy_cli.dart#L738-L805)

## Where to go next

You now have a compiling archetype class. The natural progression from here is to understand the archetype taxonomy before adding more classes, then to master the tooling that scaffolds and maintains them, and finally to see how the pieces are generated under the hood.

1. [Choosing Archetypes: Entity, Value, Union, State, and Intent](3-choosing-archetypes-entity-value-union-state-and-intent) — decide which of the five annotations each of your classes should carry.
2. [Scaffolding with the Zorphy CLI and AI Agent MCP Server](4-scaffolding-with-the-zorphy-cli-and-ai-agent-mcp-server) — the full `create`/`build`/`list`/`doctor` surface and the MCP tools for agents.
3. [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts) — what `build_runner` actually does to your `$`-prefixed declaration.
4. [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults) — the full surface of the class you just generated.

For orientation before diving deeper, return to [Overview: The Zorphy Entity Toolkit and Zero-Preset Archetype Philosophy](1-overview-the-zorphy-entity-toolkit-and-zero-preset-archetype-philosophy).