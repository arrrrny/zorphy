# Cycle Log — 1144: the polymorphic class emitter's identity surface, graded

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-16. Follow-up to the mutation sweep's survivor report for
`lib/src/emission/polymorphic_class_emitter/`.

---

## Cycle 1 — eight mutants in the identity surface were never graded

**Test-first step.** The RED came from the sweep itself, not from a new test: a
ladder-faithful run of the three cheapest `polymorphic_class_emitter/` parts
(`class_misc_helpers.dart`, `class_equality_members.dart`,
`class_spec_keys.dart`) reported **8 of 26 mutants undetected**, and the report
named exactly which behaviour each one hid.

**RED evidence (behaviour-preserving) (commands run, outputs excerpted):**

- `cd zorphy && dart run mutation_test -f all -o /tmp/z-ladder-out /tmp/z-ladder-config.xml`
  (the config is the committed manifest with `<files>` narrowed to those three,
  `<commands>` copied verbatim — a hand-written command would grade a file the
  way its author guessed, not the way the gate does)
  → `Undetected Mutations: 8 (30.77%)`, `Success: false, Quality rating: C`
  - `class_misc_helpers.dart` 1/5 — `const Code('return identical(a, b);')`
    mutated to `identical( b,a)`.
  - `class_equality_members.dart` 1/7 — `m.name = '=='` mutated to `'!='`.
  - `class_spec_keys.dart` 6/14 — `keyFields.length == 1`, the
    `substituteFieldScope(field, ancestorParameters, leafParameters)` argument
    order, `field.name == key` (both the `!=` and the `!(...)` mutation),
    `getter.name != key`, and `getter.returnType == null`.

Two distinct causes, and the first one dominates:

1. **The ladder never ran the assertions.** The cheap leg is `test/runtime`;
   these parts' paired suite lives in `test/emission/polymorphic_class_emitter/`
   and no rung named it. `class_misc_helpers.dart` is the proof: its assertion
   on the emitted `identical(a, b)` helper already existed and still graded as a
   survivor.
2. **One assertion genuinely did not exist.** `class_spec_keys.dart` had no
   paired test at all — the identity getter, the composite key typedef and the
   `ZorphyEntityBase<Id>` parameter were pinned only end-to-end, where a single
   composite fixture cannot reach the scalar short-circuit, the multi-field key
   lookup or the computed-getter branch.

**GREEN step.**

- `zorphy/test/emission/polymorphic_class_emitter/class_spec_keys_test.dart`
  (new, 6 tests): the scalar identity answers its own field and never a
  one-component record; a composite identity is one key record in declaration
  order with each component's nullability; a key component is found wherever it
  sits in the field list; a computed getter contributes its declared return
  type, and falls back to `String` when it declares none; an ancestor's field is
  redeclared in the CHILD's type parameters (`final U value`, not `final T
  value`).
- `zorphy/mutation-scope.xml`: a rung naming
  `test/emission/polymorphic_class_emitter` (13 tests, **2.98 s**) so the
  paired directory grades the parts it asserts. The analyzer-backed
  `test/emission/polymorphic_class_emitter_test.dart` beside it stays out — it
  resolves real source, and naming it would charge every survivor for that.
- `class_equality_members.dart`: the `m.name = '=='` assignment is dead — the
  method's name is set to `'operator =='` further down, unconditionally — so no
  test could ever kill its mutant. Deleted rather than asserted (AGENTS.md rule
  14: an unkillable mutant is a source-shape finding, and a call whose removal
  changes nothing cannot be killed).

**GREEN evidence:**

- `cd zorphy && dart run mutation_test -f all -o /tmp/z-ladder-out2 /tmp/z-ladder-config2.xml`
  → `Undetected Mutations: 0 (0.00%)`, `Total tests: 25`, `Success: true,
  Quality rating: A`, elapsed `0:24:21`. 25, not 26: deleting the dead
  assignment removed its mutant.
- `cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter` → 13
  tests pass.
- `cd zorphy && dart test -j 2 test/golden/entity_and_value_golden_test.dart`
  → 21 tests pass (re-run after the sweep; an earlier run raced a live mutant
  the sweep had written into `_lowerType`, which is not a regression — never
  test in a tree a sweep is mutating).
- `cd zorphy && dart test -j 2 test/release/mutation_scope_commands_test.dart
  test/release/mutation_scope_format_test.dart
  test/release/mutation_scope_inventory_test.dart
  test/release/mutation_gate_test.dart` → 38 tests pass, so the new rung is
  well-formed for every manifest gate.
