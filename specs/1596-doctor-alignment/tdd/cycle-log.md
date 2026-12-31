# TDD Cycle Log — #1596: doctor project-alignment + mirrored unit tests

Scope: `zorphy/lib/src/cli/services/doctor_service.dart` (the changed source —
step 5: pubspec/build.yaml project alignment + stale-part fix hints), mirrored
by the new `zorphy/test/cli/services/doctor_service_test.dart`. The other four
new test files mirror EXISTING (already-correct) emission/codemod surface and
change no `lib/` source; their RED proof is targeted fault injection (below).

The issue's deliverable is the five mirrored test files plus the doctor
alignment behavior two of them require. No production behavior beyond
`doctor_service.dart` step 5 is added; no golden suite or `zorphy_migrator`
fixture is touched (issue Non-Goals).

## Cycle 1 — RED: the doctor test fails against the unfixed service

**RED evidence** — `dart test -j 2 test/cli/services/doctor_service_test.dart`
against the PRISTINE `doctor_service.dart` (step 5 stashed via
`git stash push lib/src/cli/services/doctor_service.dart`):

```
$ dart test -j 2 test/cli/services/doctor_service_test.dart
00:00 +1 -1: project alignment flags stale generated part and missing
    zorphy_annotation dependency with exact fix hint [E]
  Expected: contains 'Add \'zorphy_annotation\' to dependencies or
      dev_dependencies in pubspec.yaml'
    Actual: []
  the missing zorphy_annotation dependency must carry the exact fix hint
00:00 +1 -1: Some tests failed.
```

The healthy test passes on the pristine service (health is a pure function of
the build result), which is why the RED is isolated to the alignment behavior.
→ `00:00 +1 -1: Some tests failed.`

## Cycle 2 — GREEN: step 5 lands, test green, targeted faults prove non-mask

Step 5 (`_logStalePartHints` + `_checkProjectAlignment`, via the existing `log`
seam; no `DoctorResult` change) makes the test green:

```
$ dart test -j 2 test/cli/services/doctor_service_test.dart
00:00 +2: All tests passed!
```

The four mirrored tests pass on the unfixed tree (they mirror existing
behavior), so each was proven non-mask by a targeted fault injected into its
named production file, the exact assertion failing, then the file restored.
Each fault is a **RED evidence** record (shape 1):

1. **RED evidence** — `dart test -j 2 test/migration/v3_codemod/codemod_codecs_test.dart`
   with `codemod_codecs.dart`'s `toJson` rename broken to `toWireX`:
   `00:00 +2 -1: Some tests failed.` — `Expected: contains 'user.toWire()' /
   Actual: ''`.
2. **RED evidence** — `dart test -j 2 test/migration/v3_codemod/codemod_entity_scan_test.dart`
   with `codemod_entity_scan.dart`'s `ZorphyEntity` renamed to `ZorphyEntityX`:
   `00:00 +0 -2: Some tests failed.` → `Some tests failed.` — `Expected: contains
   '@ZorphyEntity(principalKey: #id)' / Actual: '@ZorphyEntityX(principalKey:
   #id)'`.
3. **RED evidence** — `dart test -j 2
   test/emission/polymorphic_patch_emitter/member_stage_envelope_test.dart`
   with `member_stage_envelope.dart`'s `_patchKindKey` renamed to `kind`:
   `00:09 +1 -1: Some tests failed.` — `Expected: contains '\'patchKind\':
   \'shared\'' / Actual: ... '\'kind\': \'shared\' ...`.
4. **RED evidence** — `dart test -j 2
   test/emission/polymorphic_patch_emitter/member_stage_apply_test.dart`
   with `test/runtime/fixtures/notification.dart`'s `OrderNotificationPatch.apply`
   narrowing widened (`covariant OrderNotification` → `covariant Notification`):
   `00:00 +0 -1: Some tests failed.` (the typed-mismatch guard is gone).

Every faulted file was restored with `git checkout --`; the working tree
returns to pristine apart from the intended step 5.

## Final verification

- Exact issue command (`cd zorphy && dart test -j 2 <the five files>`) →
  `00:28 +11: All tests passed!` (exit 0), on the formatted tree.
- `dart format --output=none --set-exit-if-changed <touched>` → clean (exit 0).
- `dart analyze --fatal-warnings <touched files>` → `No issues found!` (exit 0).
- Package-wide `dart analyze --fatal-warnings`: 100 pre-existing issues in files
  this PR does not touch (`test/audit/_golden_matrix_probe.dart`,
  `example/`, `lib/src/parser/hierarchy_resolver.dart`, two test files) —
  disclosed, not caused by this change, not fixed.
- Existing doctor-related regression (`test/runtime/doctor_service_test.dart`,
  `test/runtime/doctor_result_test.dart`, `test/cli/commands/inspect_commands_test.dart`):
  `00:42 +61: All tests passed!` (exit 0) — the step-5 change does not regress
  the runtime doctor, the result model, or the CLI `doctor`/`validate`
  commands (a dry-run doctor on a pubspec-less dir still reports healthy, since
  step 5 skips absent config).