# TDD cycle log — #1019 Zorphy emits `.zorphy.dart` exclusively

## Cycle 1 — RED: `.zorphy.dart` is the sole Zorphy part

The template generator and the project validator were updated to the new
contract first: `zorphy create` scaffolds `.zorphy.dart`, and the validator
accepts it as the only Zorphy generated part/file (a `.g.dart` is another
generator's and neither satisfies nor is warned about).

Command:

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/runtime/project_validator_test.dart test/cli/services/project_validator_test.dart`

**RED evidence:**

→ `00:04 +15 -10: Some tests failed.`

Excerpt:

```text
00:03 +1 -1: test/runtime/project_validator_test.dart: ProjectValidator part directives and generated files a .g.dart part alone is not a Zorphy part [E]
  Expected: an object with length of <1>
    Actual: WhereIterable<ValidationFinding>:[]
...
  Expected: 'Missing part directive for 'product.zorphy.dart''
    Actual: 'Missing part directive for 'product.zorphy.dart' or 'product.g.dart''
...
00:04 +7 -10: the part directive names the colocated <library>.zorphy.dart the part is named <library>.zorphy.dart, never a _br_ mirror path [E]
  Expected: a string ending with '.zorphy.dart'
    Actual: 'todo.g.dart'
```

## Cycle 1 — GREEN

`build.yaml` drops the `.g.dart` extension and the `combining_builder` disable;
`shared_part_builder` always writes `.zorphy.dart`; the template generator and
validator expect that one part.

Command:

- `cd zorphy && dart test -j 2 test/cli/generators/entity_template_generator_test.dart test/runtime/project_validator_test.dart test/cli/services/project_validator_test.dart`

**GREEN evidence:**

→ `00:14 +191: All tests passed!`

## Cycle 2 — RED: AST-aware `.g.dart` ownership (Trap 11)

`part_directive_cleaner_test.dart` was written against the old cleaner: it
must rewrite a pure-Zorphy `.g.dart`, keep it beside an inserted
`.zorphy.dart` when another codegen annotation exists, and leave non-Zorphy
files alone.

Command:

- `cd zorphy && dart test test/migration/part_directive_cleaner_test.dart`

**RED evidence:**

→ `00:02 +4 -8: Some tests failed.`

Excerpt:

```text
00:01 +1 -1: Zorphy claims .zorphy.dart only (#1019, Trap 11) a pure-Zorphy .g.dart part is rewritten to .zorphy.dart [E]
  Expected: contains 'part \'product.zorphy.dart\';'
    Actual: 'part \'product.g.dart\';\n'
00:01 +1 -2: ... with @JsonSerializable the .zorphy.dart is inserted and .g.dart kept [E]
  Expected: contains 'part \'product.zorphy.dart\';'
    Actual: 'part \'product.g.dart\';\n'
...
00:02 +3 -8: ... a CRLF trailing newline is consumed as one unit [E]
  Expected: contains 'part \'a.zorphy.dart\';'
    Actual: 'part \'a.g.dart\';\r\n'
```

## Cycle 2 — GREEN

`PartDirectiveCleaner` walks the AST: Zorphy archetype annotations
(`@ZorphyEntity`, `@ZorphyValue`, `@ZorphyUnion`, `@ZorphyIntent`,
`@ZorphyState`, `@ZorphyModel`) and non-Zorphy codegen annotations
(`@JsonSerializable`, `@riverpod`, `@freezed`, `@RealmModel`) decide rewrite
vs insert; a file with no Zorphy archetype keeps every `.g.dart`.

Command:

- `cd zorphy && dart test -j 2 test/migration/part_directive_cleaner_test.dart test/migration/migrate_v3_test.dart`

**GREEN evidence:**

→ `00:04 +64: All tests passed!`

## Cycle 3 — GREEN: coexistence regression

`shared_part_builder_test.dart` asserts the builder's `buildExtensions` is
`{'.dart': ['.zorphy.dart']}`, that `build.yaml` declares no `.g.dart` and does
not disable `source_gen|combining_builder`, and drives the REAL builder over a
library declaring BOTH `@ZorphyValue` and `@JsonSerializable` with both part
directives: the only written asset is `lib/nodes.zorphy.dart`.

Command:

- `cd zorphy && dart test -j 2 test/emission/shared_part_builder_test.dart test/emission/shared_part_builder_format_test.dart`

**GREEN evidence:**

→ `00:43 +4: All tests passed!`

## Cycle 4 — GREEN: applied multi-entity migration

The real `migrate_v3 --apply` run over the 15-entity fixture keeps every
mandatory `.zorphy.dart` part, `build_runner` regenerates them, and the
migrated tree analyzes clean with `--fatal-infos`.

Command:

- `cd zorphy && dart test -j 2 test/migration/applied_multi_entity_migration_test.dart`

**GREEN evidence:**

→ `10:11 +4: All tests passed!`
