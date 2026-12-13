# TDD Test List — 1069: `@JsonKey` → `@ZorphyField` bridge + 3.8.2 lockstep

Feature: `zorphy migrate_v3` rewrites `@JsonKey` wire metadata on Zorphy
archetypes to the first-party `@ZorphyField`, bridges the explicit
`json_annotation` import where a `@JsonKey` survives, and the trio is cut to
3.8.2 in lockstep. RED evidence for the cycles below lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `@JsonKey(name:)` on a member of a v2 Zorphy class becomes `@ZorphyField(wireName:)` | `zorphy/test/migration/v3_codemod_test.dart` (`@JsonKey bridge (#1069)`) | COMPLETE |
| 2 | The same rewrite applies to an already-v3 archetype (`@ZorphyEntity`) | same file | COMPLETE |
| 3 | `ignore:` is carried over; a bare `@JsonKey()` becomes a bare `@ZorphyField()` | same file | COMPLETE |
| 4 | An unsupported option (`defaultValue:`) is dropped and named in a `// TODO(zorphy-migrate):` comment | same file | COMPLETE |
| 5 | A remaining non-Zorphy `@JsonKey` gains the explicit `json_annotation` import in directive order; an existing import is not duplicated | same file | COMPLETE |
| 6 | A file with no Zorphy archetype stays byte-for-byte unchanged | same file | COMPLETE |
| 7 | The replacement mirrors the archetype's import prefix (`@z.Zorphy2` → `@z.ZorphyField`) | same file | COMPLETE |
| 8 | Constructor-parameter and getter metadata are rewritten; unrelated member annotations are untouched | same file | COMPLETE |
| 9 | A part file never gains an import directive | same file | COMPLETE |
| 10 | The import anchors correctly with a library directive, with no directives, and across `dart:`/`package:`/relative imports | same file | COMPLETE |
| 11 | The three packages are version-locked at 3.8.2 with matching annotation constraints | `scripts/check_version_sync.sh` + `zorphy/test/release/version_sync_test.dart` | COMPLETE |
| 12 | The public-API golden reflects `packageVersion` 3.8.2 and the `^3.8.2` annotation constraint | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |
| 13 | The scoped mutation sweep of `v3_codemod.dart` reports 100% killed | `zorphy/mutation-scope.xml` sweep | COMPLETE (280/280 killed, quality A) |

## Not in this PR (named, not silently dropped)

- **Live `pub.dev` upload.** The release lane owns it; this PR closes on green
  analyze/test/mutation/`dart pub publish --dry-run`.
- **A full `dart test -j 2`.** Deferred to the merge gate per the brief §5 (the
  merge task is the fleet's only whole-suite owner).
