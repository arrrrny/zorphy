# Cycle Log — 1239: the lens setter casts a covariant-narrowed field to the leaf type

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-21. Issue: arrrrny/zorphy#1239.

---

## Cycle 1 — the setter casts each dispatch arm to its receiver's declaration

**Test-first step.** Wrote
`zorphy/test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart`
(two tests: the emitted arm's cast target, and the composed part analyzing clean
under `--fatal-infos`) BEFORE any production change, plus the paired unit
assertion in `zorphy/test/emission/json_pointer_emitter_test.dart`. The fixture
is the issue's reproduction verbatim:

```dart
@ZorphyEntity()
abstract class $Animal {
  $Animal? get pet;
}

@ZorphyEntity()
abstract class $Dog implements $Animal {
  @override
  $Dog? get pet;
}
```

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart`
  → `00:10 +0 -2: Some tests failed.`
  - cast-target test: expected
    `Dog _node => _node.copyWith(pet: value as Dog?)`, actual composed arm
    `Dog _node => _node.copyWith(pet: value as Animal?)`.
  - probe test:

    ```text
    error - emitted.dart:81:44 - The argument type 'Animal?' can't be assigned to the parameter type 'Dog?'.  - argument_type_not_assignable
    ```

    (the issue's exact error).

**GREEN step.** `zorphy/lib/src/emission/json_pointer_emitter.dart`:
`_rebuild` takes the static type of the lens `value` (`Object?` for the
`ZorphyLens<Root, Object?>` switch, the nested target for a `then` lens) and
casts inside each write: `_writeCast(expr, target, valueType)` casts to the
RECEIVER's declared field type (the concrete leaf's declaration, read
nearest-first from `_visibleFields`) and skips the cast when the types already
agree (a cast that cannot narrow is `unnecessary_cast`). The root's declaration
is no longer the cast target for a dispatch arm.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart test/emission/json_pointer_emitter_test.dart`
  → `00:23 +4: All tests passed!`
- The touched slice — every test naming `resolvePath` / `JsonPointerEmitter`,
  plus contract tests:
  `dart test -j 2 test/emission/json_pointer_emitter_test.dart test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart test/emission/intent_emitter_test.dart test/emission/polymorphic_patch_emitter_test.dart test/runtime/json_pointer_emitter_test.dart test/runtime/issue_1025_field_wire_metadata_runtime_test.dart test/runtime/zorphy_contract_spec_survivors_test.dart test/generation/issue_230_v3_lenses_e2e_test.dart test/audit/deterministic_structural_guards_test.dart test/contract_test`
  → `02:16 +171: All tests passed!`
- `dart analyze --fatal-infos lib/src/emission/json_pointer_emitter.dart test/emission/issue_1239_lens_setter_covariant_nullable_cast_test.dart test/emission/json_pointer_emitter_test.dart`
  → `No issues found!`
