# Changelog

All notable changes to the **zorphy** monorepo (`zorphy_annotation`, `zorphy`,
`zorphy_migrator`) are recorded here. The three packages are version-locked and
ship in lockstep. Per-package detail lives in each package's own
`CHANGELOG.md` (`zorphy/CHANGELOG.md`, `zorphy_annotation/CHANGELOG.md`,
`zorphy_migrator/CHANGELOG.md`).

## [3.11.10] - 2027-01-02

- Patch backport on the 3.11 line carrying PR #1768 (#1767): drops the named `library enums;` declaration from generated enum barrels so `^3.11.8` consumers (e.g. `zik_zak`, #1769) analyze clean without `unnecessary_library_name`. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.9] - 2026-12-31

- Publish zorphy 3.11.9 containing #1424 (#1396 dart-format fix) for the zuraffa_ui ^3.11.x fleet lockstep (#468/#496). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.8] - 2026-12-29

- Release 3.11.8. Cross-library sealed/abstract bases compile under Dart 3, fromJson nested entities and Object? nulls, CopyWith sentinel default, ImportResolver umbrella imports for $-prefixed types, and emitter dead-code cleanups (#1383, #1385, #1387, #1391, #1399, #1401, #1415, #1418, #1421). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.7] - 2026-12-27

- Release 3.11.7. Carries the #1372 `List.unmodifiable` langver-3.11 emitter fix and the #1379 build-context analysis_options resolution (#1381). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.6] - 2026-12-27

- Release 3.11.6. Generated parts are formatted at the consumer's language
  version, reversing the >=3.13 floor from 3.11.5 (#1366). Detail:
  [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.5] - 2026-12-26

- fix(zorphy): format generated parts at >=3.13 so emitter output matches repo dart format canonical (#1363, closes #1358). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.4] - 2026-12-25

- 3.11.4: mutation tooling refresh (zuraffa_mutation_test 2.0.7, zuraffa_mutation_gate 0.19.0), file decompositions and repair fixes, lock/scope refreshes. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.3] - 2026-12-24

- archetype base matching by declaring library, the ladder-extension cheap rung, and the mutation test 2.0.6 refresh. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.2] - 2026-12-23

- intent digest scoping, nested index paths and the third dependency refresh. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.1] - 2026-12-23

- descriptor patchFromWire/keyDigestFromKey and the second dependency refresh. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.11.0] - 2026-12-22

- generator fixes and the dev.59 fleet dependency refresh. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.10.2] - 2026-12-21

- union sealed-type + GraphQL codec fix, covariant lens cast, patch carrier cast, SDK 3.11 format fixed point, annotation floor bump. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.10.0] - 2026-12-20

- add typed intent/union wire codec tables and fix patch wire routing, structured patch equality, intent digests, and filter decoding (#1188, #1194, #1183, #1206, #1205).
- harden the CLI, MCP server, migrator, and strict-inference annotation sites (#1207, #1202, #1189, #1204, #1211).
- migrate to `zuraffa_mutation_test` 2.0.0 and `zuraffa_mutation_gate` 0.18.0, with the exclusion queue, ratchet, and tree guard in the shared gate (#1216, #1184, #1192).
- restore the A+ analyzer/lint and base-green baseline, raise the local full-suite step ceiling to 90 minutes, and update tooling, tests, API goldens, and the swept-file ledger (#1174, #1176, #1178, #1179, #1180, #1181, #1185, #1191, #1193, #1195, #1203, #1208, #1212, #1219, #1220, #1221). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.6] - 2026-12-17

- mirror `@ZorphyValue` spec named constructors onto the generated class (#1169) and emit an identity-free descriptor for `@ZorphyValue` nodes (#1167). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.5] - 2026-12-16

- skip the no-op Object cast in a promoted field's copyWith carrier. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.4] - 2026-12-16

- skip the no-op Object? field cast so --fatal-infos stays clean. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.3] - 2026-12-16

- follow barrel exports in the same-package closure. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.2] - 2026-12-15

- emission fixes, a green sweep baseline and the release gate. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.1] - 2026-12-14

- emit the zorphy wire annotation and resolve a kept @JsonKey. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.9.0] - 2026-12-14

- v2 residue removed: `List_E`, `Opt`/`OptExtension`, legacy `Patch<T>`, `MergeMode`, the smart-merge module and `ZorphyScalarKeyAccess`; `zorphy_annotation` now depends on `crypto` + `meta` only (#1027). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.5] - 2026-12-14

- intent discriminator validation and the tag local. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.4] - 2026-12-13

- Cross-library union-root mock seeding (#1086). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.3] - 2026-12-13

- Mock seeder fix: @ZorphyMock hint before default, union-root MockData seeding. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.2] - 2026-12-13

- `migrate_v3` bridges `@JsonKey` wire metadata to `@ZorphyField` and adds the explicit `json_annotation` import where it is still needed (#1069). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).
- Zorphy 3.8.2 — Wave 1 boundary contracts, opt-in wire capability, generic dispatch codecs. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.1] - 2026-12-13

- The migration hierarchy walk is bounded so a mutated guard cannot consume the host (#1058), and the archetype bases stay memberless for pre-3.7.0 parts (#1056). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.8.0] - 2026-12-13

- value-object collection immutability + generic wire collections. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.7.0] - 2026-12-12

### Fixed

- **Generic field types stay intact through the CLI (#1021).** `create --field`
  and `add-field --field` no longer split a type on its inner comma, and
  normalization no longer erases nullability inside type arguments.

### Changed

- **The emitter directory is one: `lib/src/emission/` (#1021).** The
  `lib/src/emitters/` directory is gone; its two emitters moved. Consumers
  reaching them through `implementation_imports` use the `emission` path.

## [3.6.2] - 2026-12-12

### Fixed

- **Declared constructor defaults survive the boundary (#1018/#1022).** A field
  with a default in the archetype spec keeps it on `fromTrusted` and on the
  wire decode, so a payload that omits the field no longer decodes to `null`
  where the source promised a value.

## [3.6.1] - 2026-12-12

### Fixed

- **An unresolved nullable field keeps its source `?` (#1013).** On the first
  build after a v2 -> v3 migration the part that declares a not-yet-generated
  archetype does not exist, so the analyzer reports no nullability suffix; the
  author's `?` is now recovered from the source text instead of being dropped.
- **`zorphy migrate` warns when a class subtypes a generated archetype
  (#1014).** The warning names the subtype and the archetype it moves under,
  fires on `apply` as well as the dry run, stays silent for an annotated or a
  same-library subtype, and does not fire on an unrelated same-named class.
- **The 3.6.0 release artifacts are synced.** `api.txt`, the install snippets,
  the dependency-pin record and the workspace locks all move to the line this
  release actually ships (#1017).

## [3.6.0] - 2026-12-11

- A generic `@ZorphyIntent` leaf decodes through its descriptor (#1011): the
  generated descriptor answers `fromWire` for the leaf's own type parameters.
  The mutation scope also records the two files the push twin never graded
  (#1010). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md),
  [zorphy_annotation/CHANGELOG.md](zorphy_annotation/CHANGELOG.md).

## [3.5.0] - 2026-12-11

- Entity patches emit element-level collection deltas (#1001): a patch over a
  collection field carries the field's own delta, `PatchValue.changedPaths`
  reports ELEMENT pointers, and `ZorphyPatch.conflictingPaths` compares at
  JSON-pointer token boundaries (#846). Requires
  `zorphy_annotation ^3.5.0`, which publishes the patch API the emitted code
  calls. Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md),
  [zorphy_annotation/CHANGELOG.md](zorphy_annotation/CHANGELOG.md).

## [3.4.0] - 2026-12-11

- Declared indexes on the descriptor (`@ZorphyIndex`, #996) and typed composite
  principal keys (#997). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.9] - 2026-12-11

- The version banner follows the pubspec again: `packageVersion` is bumped with
  the manifest (#1005). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.8] - 2026-12-11

- An enum reaches the patch wire codec as a wire kind, so a patch field whose
  type is an enum round-trips through `toWire` / `fromWire` (#1002, #1003).
  Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.7] - 2026-12-11

- Mutation-ratchet survivors, annotation hint pins and the CLI version banner.
  Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.6] - 2026-12-10

- Generic intent descriptors fail closed, union computed getters stay getters,
  `@ZorphyRedacted()` fields stay redacted in `toString()`, and the v3 codemod
  resolves nullable id aliases (#272, #972, #969, #966). Detail:
  [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.5] - 2026-12-10

- A generated intent keeps the declaration's `implements` clause, and a marker
  generic interface is kept while a member-bearing one is refused with
  `ZORPHY_E006` (#864). Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.4] - 2026-12-10

- The base-descriptor shim (#955), the mutation gates, and the parser spread.
  Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md).

## [3.3.3] - 2026-12-10

### Changed

- **`zuraffa_mutation_gate` 0.10.0.** `--command-timeout SECONDS`, with
  `MUTATION_COMMAND_TIMEOUT` as the fallback, bounds each mutant's test command
  in the manifest a run emits. The scope manifest keeps its own value by
  default, so nothing changes unless a caller asks; the gate adapter now
  forwards the flag.
- **`zuraffa_ci` 0.3.0** is the local runner: `--mutation` runs the whole
  mutation chain and grades it, `--parallel N` runs jobs concurrently with a
  `git worktree` per job, `--optimal` derives the parallelism from this machine,
  and `--timeout` bounds a step.

### Fixed

- **The queue janitor's schedule was invalid.** `cron: '13 3,15 * * * *'` has six
  fields and GitHub takes five, so the workflow never scheduled and every push
  created a run named after the file path that failed with no job. The one job
  whose purpose is to free starved concurrency slots had itself been starved.
  `test/release/workflow_cron_test.dart` now fails on any cron that is not five
  fields, naming the file, line and expression.

### Note

- Master advances past 3.3.2, which was cut from a release branch that never
  merged back: the registry and this tree had disagreed on the version while
  master carried 169 further commits. The internal `zorphy_annotation`
  constraint names `^3.3.2`, the previously published base line: a release must
  not depend on itself, so the constraint names what is already on the registry
  and the new version satisfies it.

## [3.2.0] - 2026-12-07

All three packages move in lockstep at 3.2.0.

- `zorphy` gains the opt-in `zorphy_contract_test` builder, which emits a
  mutation-ready contract suite (`test/contracts/<library>_zorphy_contract_test.dart`)
  beside every archetype library, plus the `type_overrides` option for a field
  whose type is not resolvable during the build.
- `zorphy` fixes a declared `schemaVersion` field losing the wire key to the
  reserved version envelope.
- `zorphy_annotation` and `zorphy_migrator` have no API or functional change.

## [3.0.3] - 2026-12-03

Patch release driven by the mutation gate. The two lib changes are equivalence
refactors that remove mutants no test could distinguish; the rest is gate
hardening. No behaviour change. Package-level detail is in each package's
`CHANGELOG.md`.

### Changed

- `V3Codemod` (`zorphy`) derives the line start from the source prefix, and its
  formal-parameter hooks no longer recurse into a subtree that holds no
  declaration — the same collected types, without the unkillable boundaries.
- `NamingUtils.extractTypeReferences` (`zorphy`) matches type names with a
  single `\w*` class, the same result for conventional Dart type names.

### Internal

- Mutation rows gated at zero survivors: row 52
  (`zorphy_annotation/lib/src/patch.dart`), row 54
  (`zorphy/lib/src/migration/v3_codemod.dart`), row 61
  (`zorphy/lib/src/cli/utils/naming_utils.dart`), row 62
  (`zorphy/lib/src/cli/models/validation_result.dart`) and row 67
  (`zorphy/lib/src/cli/models/entity_config.dart`).
- New kill-set non-regression guard: a row's kill set can no longer shrink
  silently between runs (#562).
- Equivalent-mutant removal now requires a behaviour-preserving RED path
  (specs/392): the equivalence is demonstrated by a failing test before the
  mutant is dropped, instead of being deleted by hand.
- CI cancels superseded runs and a sharded mutation run reports its survivors.

## [3.0.2] - 2026-12-03

Monorepo view of the 3.0.2 patch release. Package-level detail is in each
package's `CHANGELOG.md`.

### Fixed

- **Sealed union roots emit an abstract `toWire` declaration (#560).** The
  dispatch body on a sealed root was unreachable — every concrete leaf
  overrides `toWire` — and left an unkillable `maxDepth` mutant at the root.
- **Mock seeders emit `seed.isEven` for a `bool` field with an even per-field
  offset (#561).** An even offset carries no parity information, so the
  additive form was a provably equivalent mutant; odd offsets keep it.

### Documentation

- `README.md` rewritten to the lean repo template: a runnable first snippet,
  a contents index, one section per capability (archetypes, patches, wire
  codecs, descriptor, filters, unions, generics, CLI/MCP), a constraints table,
  development and release sections. Removes the expired launch-promo banner,
  the sponsor/advertising block and the emoji headings.
- Corrects the documented build output: Zorphy 3 writes one colocated part per
  library (`<library>.zorphy.dart`, or `<library>.g.dart` for CLI scaffolds) as
  a plain `build_to: source` output. The `lib/_br_/` mirror tree described
  previously was the retired pre-release draft and never shipped.
- Corrects the analyzer support claim to the published constraint
  (`analyzer: ^14.0.0`); the 13.x leg is retired.
- Replaces the frozen Docusaurus site with an Astro + Starlight site in
  `website/`, served at <https://zuraffa.com/zorphy/> (#539, #543). The
  Docusaurus deploy workflow was removed in #531 and the README link in #536,
  leaving the published site frozen at its last deploy with no update path; the
  new site is built by the `docs-build` gate and published from
  `arrrrny/zuraffa`.

### Release tooling

- **Every release now updates the READMEs.** `scripts/publish.sh` rewrites each
  install snippet (`README.md`, the three package READMEs and the docs-site
  getting-started guide) to `^<version>` in the release commit. 3.0.1 shipped
  to pub.dev while every README still advertised `^3.0.0`, so the package's own
  landing page pointed consumers at a three-releases-old line.
- **Every release now creates its GitHub release.** After the tags are pushed,
  `publish.sh` creates `v<version>` with the changelog section as its body
  (marked `--prerelease` for `-dev.N` / `-rc.N`) and tolerates an existing
  release. 3.0.1 had no tag and no release at all.
- **`publish.sh` bumps the constraint snapshot and resolves the locks in the
  right order.** The `dependency_constraints_unchanged_test.dart` snapshot now
  advances with the `^<version>` bump, and the locks are regenerated *after*
  the bump — a `^<version>` constraint excludes the previously published
  version, so a lock generated before it is unsatisfiable.
- **The 3.0.1 record is restored** in all four changelogs, verbatim from the
  published packages.

## [3.0.1] - 2026-12-02

Published to pub.dev from a worktree: the `schemaVersion` wire envelope plus the
`migrateWire` upcaster (#542), and the `$`-escaping (#534), descriptor-rebuild
(#535), generic-union `hashCode` (#474), `changeTo*` lowering (#460),
`migrate_v3` part-directive (#538) and `analyzer_compat` lock fixes. It shipped
with no git tag, no GitHub release and no committed changelog entry — the gap
3.0.2's release tooling closes.

## [3.0.0] - 2026-11-30

Zorphy 3.0.0 is a breaking major. It drops every legacy preset and `generate*`
toggle and unifies all five **zero-preset archetypes** — `@ZorphyEntity`,
`@ZorphyValue`, `@ZorphyUnion`, `@ZorphyState`, `@ZorphyIntent`. A class carries
exactly one archetype that names what it IS; polymorphism is declarative
(`discriminator`, `explicitSubTypes`, `principalKey`).

### Migrating v2 → v3

> **Never hand-edit v2 annotations to migrate.** Bump `zorphy` and
> `zorphy_annotation` to `^3.0.0` (they move in lockstep), run `dart pub get`,
> then run the bundled `migrate_v3` codemod. The `migrate_v3` executable ships
> with 3.0, not with 2.x.

```bash
dart run zorphy:migrate_v3 <path>          # dry-run preview
dart run zorphy:migrate_v3 <path> --apply  # rewrite in place
```

The codemod strips every `preset:` / `generate*` argument and emits the
zero-preset v3 archetypes plus the `fromWire` / `toWire` codecs. After migrating,
delete the 2.x `<file>.zorphy.dart` files and any hand-written
`part '*.zorphy.dart';` line, then run `dart run build_runner build` (3.0 emits
one shared `<library>.part.dart` and `build_runner` inserts the `part` directive).

### v2 → v3 at a glance

| v2 (removed) | v3 (replacement) |
| --- | --- |
| `@Zorphy(...)` / `@Zorphy2(...)` on an `id`-bearing class | `@ZorphyEntity(principalKey: #id)` |
| `@Zorphy(...)` on an `id`-less class | `@ZorphyValue()` |
| `@ZorphySealed(...)` / `$$Base` sealed roots | `@ZorphyUnion()` (closed) / `@ZorphyState()` (composed) |
| every `preset:` / `generate*` argument (`generateJson`, `generatePatch`, `generateCompareTo`, `generateFilter`, `generateCopyWithFn`, `explicitSubTypes`, `nonSealed`, `hidePublicConstructor`, …) | deleted — an archetype names what the class IS; polymorphism is `discriminator` + `explicitSubTypes` on the annotation |
| `copyWith(...)` / `copyWithField(...)` / `copyWithFn(...)` | `ZorphyPatch` — `EntityPatch.diff(before, after).apply(target)` |
| `toJson()` / `fromJson()` / `toJsonLean()` | `toWire()` / `fromWire()` (the v3 wire codecs; no JSON codec is generated) |
| `<Entity>Patch.create()..withX(...)` + `patchWith<Entity>(...)` | `<Entity>Patch.diff(before, after)` + `patch.apply(target)` (`compose` / `invert` / `changedPaths` for three-way sync) |
| `compareTo<Entity>(other)` | `<Entity>.descriptor` + `Field<E, T>` selectors and the patch `changedPaths` / `conflictingPaths` |
| `Entity.descriptor` (implicit) | `Entity.descriptor` — a reflection-free `ZorphyEntityDescriptor<T>` (`principalKeyField`, `fields`) |
| hand-written `part '*.zorphy.dart';` + per-file `<file>.zorphy.dart` | one shared `<library>.part.dart`; `build_runner` inserts the `part` directive |
| `dart run build_runner build --delete-conflicting-outputs` | `dart run build_runner build` (the flag was removed in build_runner 2.17) |

### From Morphy

1. Replace `@Morphy` with the appropriate v3 archetype.
2. Replace the `morphy_annotation` dependency with `zorphy_annotation`.
3. Replace the `zikzak_morphy` dependency with `zorphy`.
4. Run `dart run build_runner clean`, then `dart run build_runner build`.

## [2.0.0]

A major release with a small, deliberate breaking surface — most projects upgrade
with zero code changes.

To upgrade from 1.x:

1. Set `zorphy_annotation: ^2.0.0` under `dependencies` and `zorphy: ^2.0.0`
   under `dev_dependencies`, then run `dart pub get`.
2. Run `dart run build_runner build` to regenerate.

What changed:

- `analyzer` constraint widened to `>=13.0.0 <15.0.0` (14.x resolves without
  overrides).
- `@zorphy` const users (filter descriptors): both paths are consistent
  (`standard` preset → `generateFilter: true`); annotate `@Zorphy(generateFilter:
  false)` to keep exact 1.9.0 output.
- `@zorphy2` alias keeps working (behaves like `@zorphy`); deprecated, to be
  removed in a later major.
- Fieldless explicit subtypes emit a minimal patch class + identity `patchWith`
  (additive only).
- Coming from freezed: use the `zorphy_migrator` codemod.
