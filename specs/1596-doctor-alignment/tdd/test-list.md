# TDD Test List — 1596: doctor project-alignment + mirrored unit tests

Feature: `zorphy/lib/src/cli/services/doctor_service.dart` gained a project-alignment
step (pubspec/build.yaml checks + stale-part fix hints); the issue's deliverable
is that step plus five mirrored unit tests. Only the doctor step is a new
production behavior — the other four mirror EXISTING emission/codemod surface and
change no `lib/` source; their RED proof is targeted fault injection, recorded
in `tdd/cycle-log.md`.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `doctor_service` reports healthy when pubspec, build.yaml, and generated parts align | `zorphy/test/cli/services/doctor_service_test.dart` | DONE |
| 2 | `doctor_service` flags a stale generated part and a missing `zorphy_annotation` dependency with the exact fix hint | `zorphy/test/cli/services/doctor_service_test.dart` | DONE |
| 3 | Codemod rewrites legacy `@ZorphyJson` codec annotations and preserves custom converter arguments | `zorphy/test/migration/v3_codemod/codemod_codecs_test.dart` | DONE |
| 4 | Codemod reports a structured diagnostic on a malformed codec expression without corrupting source | `zorphy/test/migration/v3_codemod/codemod_codecs_test.dart` | DONE |
| 5 | Codemod entity scan discovers multi-part entities and ignores commented-out `@Zorphy` annotations | `zorphy/test/migration/v3_codemod/codemod_entity_scan_test.dart` | DONE |
| 6 | Codemod entity scan resolves generic type parameters and nullable fields deterministically | `zorphy/test/migration/v3_codemod/codemod_entity_scan_test.dart` | DONE |
| 7 | Patch emitter emits a discriminated wire envelope for sealed subtypes with explicit discriminator key | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_envelope_test.dart` | DONE |
| 8 | Patch emitter rejects colliding subtype discriminators with a deterministic error | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_envelope_test.dart` | DONE |
| 9 | Patch applier applies a nested subtype patch without clobbering sibling fields | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_apply_test.dart` | DONE |
| 10 | Patch applier throws a typed mismatch when applying subtype A patch to subtype B instance | `zorphy/test/emission/polymorphic_patch_emitter/member_stage_apply_test.dart` | DONE |

## Not covered by a test, and why

- No production behavior beyond `doctor_service.dart` step 5 is added (issue
  Non-Goals): no golden suite or `zorphy_migrator` fixture is touched, so no row
  names them.
