# Cycle Log — 1152: no `as Object?` cast on a widened `Object?` field

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-16. Issue: arrrrny/zorphy#1152.

---

## Cycle 1 — a top-typed cast target is omitted on every write path

**Test-first step.** Wrote
`zorphy/test/emission/issue_1152_object_field_unnecessary_cast_test.dart`
BEFORE touching the emitters: it resolves real Dart source through the
analyzer and asserts (a) a library carrying an `Object?` field (plain entity,
subtype-only field, `Object?` principal key, intent) composes with no
`as Object?` anywhere, and (b) the plain entity's composed part analyzes clean
under `dart analyze --fatal-infos`.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1152_object_field_unnecessary_cast_test.dart`
  → `00:19 +0 -3: Some tests failed.`
  - the analyze probe over the entity part:
    `warning - emitted.dart:157:54 - Unnecessary cast. Try removing the cast. - unnecessary_cast`
    (the JSON-pointer lens setter `root.copyWith(payload: value as Object?)`),
    `warning - emitted.dart:180:13 - ... unnecessary_cast` (the copyWith
    carrier `: payload as Object?,`) and
    `warning - emitted.dart:587:53 - ... unnecessary_cast` (the descriptor
    write bridge `(entity, value) => entity.copyWith(payload: value as Object?)`).
  - the text assertion over the wider fixture counted 17 literal `as Object?`
    emissions before the fix, including the subtype lens write
    (`Child _node => _node.copyWith(extra: value as Object?)`) and
    `return BoundaryOk(c0 as Object?);` from `decodeKey`.

**GREEN step.** Implemented (smallest change set):

- `zorphy/lib/src/helpers/field_cast.dart`: `castCanNarrow(type)` is false for
  the top type `Object?` (every expression is already assignable to it), and
  `narrowingCast(expr, type)` returns `expr` unchanged when the cast cannot
  narrow. `fieldCastExpression` now routes its plain-cast branch through it.
- Applied `narrowingCast` at every site that casts a widened value back to a
  field's declared type: `json_pointer_emitter.dart` (visible lens set and
  `_subtypeWrite`), `entity_descriptor_generator/diff_helpers.dart`
  (`_rebuild`), `entity_descriptor_generator/key_helpers.dart` (`decodeKey`),
  `polymorphic_class_emitter/class_value_members.dart` (copyWith carrier),
  `intent_emitter/class_members_copy_with.dart` (intent carrier) and
  `polymorphic_patch_emitter/member_stage.dart` (`_applyArgument`).

**GREEN evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1152_object_field_unnecessary_cast_test.dart`
  → `00:18 +2: All tests passed!`
- `cd zorphy && dart analyze <the 11 touched files>` → `No issues found!`
- the paired-test slice (`json_pointer_emitter`, `entity_descriptor_generator`,
  `entity_descriptor`, `polymorphic_class_emitter`, `intent_emitter`,
  `polymorphic_patch_emitter`, `runtime/helpers_evaluated`,
  `release/wire_capability_matrix`) → see the PR body's recorded summary.

---

## Cycle 2 — the mirror pairs for the touched sources

**Pairing step (after Cycle 1, recorded honestly).** AGENTS.md rule 9 requires
a changed source's mirrored asserting test in the same PR, and the pairing gate
flagged `intent_emitter/class_members_copy_with.dart` as unpaired. Added
`zorphy/test/emission/intent_emitter/class_members_copy_with_test.dart` and an
`Object?` case to the `fieldCastExpression` group in
`zorphy/test/runtime/helpers_evaluated_test.dart`.

**RED evidence against the pre-fix lib** (`git restore --source=HEAD^ -- zorphy/lib`):

- `cd zorphy && dart test -j 2 test/emission/intent_emitter/class_members_copy_with_test.dart`
  → `00:13 +0 -1: ... [E]`
  - `Expected: not contains 'as Object?'`
  - `Actual: … payload: _zorphyCopyWithIdentical(payload, _sentinel) ? _value.payload : payload as Object?, …`

**GREEN evidence (lib restored to HEAD):**

- `cd zorphy && dart test -j 2 test/emission/intent_emitter/class_members_copy_with_test.dart`
  → `00:11 +1: All tests passed!`
- `cd zorphy && dart test -j 2 test/runtime/helpers_evaluated_test.dart`
  → the `a top-typed target needs no cast (#1152)` case passes with the rest
  of the file.
