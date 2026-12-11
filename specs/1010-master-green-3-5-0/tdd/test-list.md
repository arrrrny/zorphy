# TDD Test List — 1010: master green at 3.5.0

Feature: the release tree at 3.5.0 is base-green — the emitter emits what the
constitution and the reviewed feature work say it should (one JSON-Pointer
literal per field, zero `StringBuffer` in `lib/src/emission/**`), and every
release artifact (api.txt, README install snippets, root CHANGELOG, dependency
record) matches the version being published.

`zorphy_annotation` 3.5.0 is already on pub.dev, so the version numbers are
fixed inputs here, not outputs.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A composed library carries exactly ONE pointer literal per field: the patch's `changedPaths` and the descriptor's `decodeKey`/`validateKey` read `<Entity>.<field>Pointer` instead of re-emitting it (#802, #803) | `zorphy/test/runtime/json_pointer_emitter_test.dart` | COMPLETE |
| 2 | The patch emitter takes the entity's pointer allocation on all four `emit*` paths, and keeps the literal when no allocation is given or the field is not named by one | `zorphy/test/emission/polymorphic_patch_emitter_test.dart` | COMPLETE |
| 3 | The descriptor renders `<Entity>.<field>Pointer` in a key violation (still a `const` expression) and falls back to the literal without an allocation | `zorphy/test/emission/entity_descriptor_generator_test.dart` | COMPLETE |
| 4 | The composer threads the allocation to the patch and the descriptor, so the composed output carries the literal once (#802/#803) | `zorphy/test/emission/archetype_composer_test.dart` | COMPLETE |
| 5 | No Dart-source emitter under `lib/src/emission/**` or `lib/src/emitters/**` assembles source with a `StringBuffer` (#368, constitution §3.1) | `zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart` | COMPLETE |
| 6 | The patch emitter's evaluated pins describe the #1009 emission (per-field `patch_<member>` change locals, whole-map and map-delta decode) | `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart` | COMPLETE |
| 7 | A `$`-bearing composite key component is escaped in the descriptor's `encodeKey` map, and the composed library analyzes clean | `zorphy/test/emission/dollar_field_name_escape_test.dart` | COMPLETE |
| 8 | The committed `api.txt` is the public API this tree generates (#807) | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |
| 9 | Every README/guide install snippet advertises the version being released | `zorphy/test/release/release_artifacts_test.dart` | COMPLETE |
| 10 | The root CHANGELOG carries an entry per shipped package version, newest first (#999) | `zorphy/test/release/root_changelog_test.dart` | COMPLETE |
| 11 | The dependency-constraint record matches the version-locked `^3.5.0` internal constraint | `zorphy/test/release/dependency_constraints_unchanged_test.dart` | COMPLETE |
| 12 | The fast mutation scope stays spawn-free and green (it exercises the runtime suite the fixes above land in) | `zorphy/test/release/mutation_scope_guard_test.dart` | COMPLETE |
| 13 | The monorepo naming gate scans the whole tree in ONE pass (one `awk`, not one per file), so it cannot outrun the test timeout under `-j 2` | `zorphy/test/audit/class_name_convention_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the three cycles record which failures
were SOURCE defects the pins caught and which were stale pins/goldens after a
reviewed feature (#997, #1001/#1009), with the commands and output for both
sides.
