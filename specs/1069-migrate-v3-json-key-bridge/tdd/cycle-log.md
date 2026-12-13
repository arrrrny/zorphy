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

