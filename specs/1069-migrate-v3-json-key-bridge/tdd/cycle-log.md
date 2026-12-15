# Cycle log — #1069: `@JsonKey` → `@ZorphyField` bridge + 3.8.2 lockstep

## Cycle 1 — `migrate_v3` bridges `@JsonKey` to `@ZorphyField`

**RED step.** Added the bridge group to the paired test
(`zorphy/test/migration/v3_codemod_test.dart`): a v2 archetype field, a v3
archetype field, `ignore:` carried over, an unsupported option flagged, the
explicit `json_annotation` import bridged when a non-Zorphy `@JsonKey` remains,
no duplicate import, a non-Zorphy file untouched, the archetype import prefix
mirrored, constructor-parameter metadata, a bare `@JsonKey()`, unrelated
member annotations, getter metadata, directive ordering and the insertion
anchors.

**RED evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart`
  → `00:00 +28 -8: Some tests failed.`

**GREEN step.** `V3Codemod._collectJsonKeys` rewrites `@JsonKey` metadata on the
members (fields, getters, constructor parameters) of every class carrying a
Zorphy archetype, v2 or v3: `name:` becomes `wireName:`, `ignore:` is carried,
and any other option is dropped with a `// TODO(zorphy-migrate):` comment that
names it. `V3Codemod._ensureJsonAnnotationImport` adds the explicit
`import 'package:json_annotation/json_annotation.dart';` (in directive order)
when a Zorphy file still carries a `@JsonKey`, so the 3.9.0 removal of
`zorphy_annotation`'s re-export cannot break non-Zorphy declarations.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart`
  → `00:00 +41: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/ test/runtime/migrate_v3_runner_test.dart`
  → `01:00 +138: All tests passed!`
- `cd zorphy && dart analyze lib/src/migration/v3_codemod.dart test/migration/v3_codemod_test.dart`
  → `No issues found!`

## Cycle 2 — 3.8.2 lockstep release

**Verification.** The three packages (and the internal `zorphy_annotation`
constraints, the constraint snapshot, `version.dart`, the README/docs install
snippets and the CHANGELOGs) move to `3.8.2` together, and `api.txt` is
regenerated from the new tree.

**GREEN evidence.**

- `./scripts/check_version_sync.sh`
  → `OK: all 3 packages at version 3.8.2, with matching zorphy_annotation dependency constraints`
- `cd zorphy && bash tool/api_summary_regenerate.sh --check`
  → exit 0 (the committed `api.txt` is the API this tree generates)
- `cd zorphy_annotation && dart pub publish --dry-run` → `Package has 0 warnings.` (exit 0)
- `cd zorphy_migrator && dart pub publish --dry-run` → `Package has 0 warnings.` (exit 0)
- `cd zorphy && dart pub publish --dry-run` → exit 65 on 4 pre-existing warnings
  (checked-in files ignored by `.gitignore`, the `docs`→`doc` rename hint, and two
  undeclared `crypto` imports in old tests) that name no file this change touches
- `cd zorphy && dart test -j 2 test/release/ test/version_test.dart test/api/api_summary_golden_test.dart`
  → all passed (the `tdd_backfill_completeness` gate was red on master for the
  missing 1025 test list, backfilled in this PR)

**Mutation evidence.** The scoped sweep of `lib/src/migration/v3_codemod.dart`
(280 mutants) runs the migration oracle for this file — the runtime survivor
kill set, the paired migration tests, the migrate_v3 corpus, then the
non-writing format check the release ladder uses:

- `cd zorphy && bash ../scripts/mutation_gate.sh --scope <one-file config> --run <one-file config> --out <dir>`
  → `Undetected Mutations: 0 (0.00%)`, `Success: true, Quality rating: A`
  → `mutation_gate: pass — 100% of 280 mutants killed in the mutation scope`


## Cycle 3 — review fixes: part-file import TODO, unused-import removal

**RED step.** Extended the bridge group in the paired test
(`zorphy/test/migration/v3_codemod_test.dart`) with the #1075 review findings:
a part file that still carries a `@JsonKey` is told which import its library
needs (and gains no import directive), a part file whose `@JsonKey` was fully
bridged gains no TODO, an import left unused by the bridge is removed while the
surrounding import lines survive, a leading header comment stays above an
inserted import, and the import is kept while another `json_annotation` symbol
or a prefix is in use.

**RED evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart`
  → `00:00 +46 -4: Some tests failed.`

**GREEN step.** `V3Codemod._ensureJsonAnnotationImport` now short-circuits
when the text mentions neither `JsonKey` nor the import; a part file that
still carries a `@JsonKey` gets a `// TODO(zorphy-migrate):` naming the import
its library needs; the `json_annotation` import is removed once every
`@JsonKey` was bridged and no other json_annotation symbol (or prefixed
reference) remains; and an inserted import is anchored below a leading `//`
header comment instead of above it.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart`
  → `00:00 +50: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/ test/runtime/migrate_v3_runner_test.dart`
  → `01:20 +152: All tests passed!`
- `cd zorphy && dart analyze lib/src/migration/v3_codemod.dart test/migration/v3_codemod_test.dart`
  → `No issues found!`

## Cycle 4 (#1118) — a part's import moves into its owning library

**RED step.** Extended the paired `v3_codemod_test.dart` with
`V3Codemod.resolvePartImports` cases (relative part-of resolved against the
tree, sorted insertion, no duplicate, `package:`/named/out-of-tree parts keep
the TODO, no `@JsonKey` leaves the file alone, idempotence), and added the
mirror pair `zorphy/test/migration/migrate_v3_runner_test.dart` for the
runner integration (`--apply` moves the import, dry run lists both sides).

**RED evidence.**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_runner_test.dart test/migration/v3_codemod_test.dart`
  → `00:00 +3 -4: Some tests failed.`
  - `test/migration/v3_codemod_test.dart: loading` (`Member not found: 'V3Codemod.resolvePartImports'`)
  - `part-of import handling --apply moves the import into the owning library`
  - `part-of import handling dry run lists both sides without writing`

**GREEN step.** `V3Codemod.resolvePartImports` resolves a relative
`part of 'user.dart';` against the part's directory. When that library is in
the migrated set it inserts `package:json_annotation/json_annotation.dart` in
directive order (never duplicating it) and removes the part's TODO. A
`package:`/named part, or a library outside the set, keeps the TODO as the
documented boundary. The runner transforms every file first, then resolves the
part imports, then writes/lists the final sources.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/v3_codemod_test.dart test/migration/migrate_v3_runner_test.dart test/migration/v3_codemod/codemod_json_key_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:01 +105: All tests passed!`
- `cd zorphy && dart analyze lib/src/migration test/migration`
  → `No issues found!`
