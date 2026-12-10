# Cycle Log — 972: a union variant's computed getter is a getter, not a wire field

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-10. Issue: arrrrny/zorphy#972.

---

## Cycle 1 — a body-carrying getter is a computed member, not payload (U1–U3)

**Test-first step.** Wrote `zorphy/test/emission/issue_972_computed_getter_test.dart`
(3 tests: emitted-getter shape, no wire key, generated surface analyzes clean +
the wire refuses the key at runtime) BEFORE any production change. The fixture is
the issue's reproduction verbatim:

```dart
@ZorphyUnion(discriminator: 'kind')
abstract class $DocumentLink {
  String? get documentId;
}

@ZorphyValue()
class $PaginationLink implements $DocumentLink {
  @override
  String? get documentId => null; // pagination addresses its own document
}
```

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_972_computed_getter_test.dart`
  → `00:36 +0 -3: Some tests failed.`
  - emitted-getter test: expected `@overrideString?getdocumentId=>null;`,
    actual output carries `finalString?documentId;` and
    `constPaginationLink.fromTrusted({this.documentId});` (the getter body is gone).
  - wire-key test: expected NOT `rawMap['documentId']`, but the leaf decodes
    `finalObject?raw_documentId=rawMap['documentId'];` and strict mode lists
    `<String>{'documentId','kind'}.contains(key)`; `toWire` emits `map['documentId']`.
  - runtime test (probe package, `dart run bin/check.dart`):
    `Bad state: tolerant decode stored documentId: leaked` (exit 255) — the
    strict payload is accepted instead of refused.

**GREEN step.** Implemented (smallest change set):

- `zorphy/lib/src/parser/hierarchy_resolver.dart`: `_isComputedGetter`
  (origin declaration, not abstract, not external) is skipped by
  `_declaredFields`; `_computedGetters` records name/return type/body source on
  the node (source `?` re-applied, since the shared type helper strips it).
- `zorphy/lib/src/parser/polymorphic_ir.dart`: `ZorphyNodeIr.computedGetters` +
  `isComputedMember(name)` (self or any transitive ancestor).
- `zorphy/lib/src/emission/polymorphic_class_emitter.dart`: the getter is
  emitted verbatim (`@override` when an ancestor declares the name) and the
  inherited-field union skips computed names.
- Every inherited-payload union skips computed names: `archetype_composer.dart`
  (sentinel decision, patch payload, boundary payload), `entity_descriptor_generator.dart`,
  `lens_emitter.dart`, `json_pointer_emitter.dart`, `entity_fields_generator.dart`,
  `polymorphic_morphing_emitter.dart`, `mock_fixture_emitter.dart`, `intent_emitter.dart`.
- `json_pointer_emitter.dart`: a resolvePath setter arm whose leaf computes the
  member degrades to `_ => root` (the leaf has no `copyWith` parameter).
- `boundary_codec_emitter.dart`: helper selection counts only concrete leaves'
  payloads (a dispatch node decodes no field), so no unused `_boundaryAs` is
  emitted once the only stored field is computed.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/issue_972_computed_getter_test.dart`
  → `00:36 +3: All tests passed!`
- Composed leaf now reads `@override String? get documentId => null;`, strict
  keys are `<String>{'kind'}`, and the probe's `dart analyze --fatal-infos` over
  the generated library reports `No issues found!`

---

## Cycle 2 — the body alone is not enough; an OVERRIDE is what is computed (U4)

The U1–U3 rule classified every body-carrying getter as computed. Nine
`test/runtime/` assertions say otherwise: they declare payload as a getter with
a body (`bool get paid => true;` on `$Order`, `bool get synced => true;` under
`@ZorphyDomainBool()`, the enum-collection getters) and expect those names in the
field list.

**RED evidence (command run, output excerpted):**

- `dart test test/runtime/` → `01:14 +1284 -9: Some tests failed.`

```text
Failing tests:
  test/runtime/hierarchy_resolver_evaluated_test.dart: declared fields constructor defaults are read per field name
  test/runtime/hierarchy_resolver_evaluated_test.dart: declared fields domain-bool is read from field and getter annotations
  test/runtime/hierarchy_resolver_evaluated_test.dart: declared fields enum fields carry values; collection element enums are named
  test/runtime/hierarchy_resolver_evaluated_test.dart: declared fields getters and fields are collected in declaration order, statics skipped
  ... and 5 more
```

and the field list collapsed from eleven names to four:

```text
  Expected: ['id', 'count', 'note', 'archived', 'paid', 'synced', 'tier',
             'tierHistory', 'tierMatrix', 'tierByOwner', 'tags']
    Actual: ['id', 'count', 'note', 'archived']
```

**Decision.** #972's own fixture is a variant that *overrides* a getter its root
already declares (`implements $DocumentLink`, `String? get documentId => null`).
That override adds no wire key — the root already declares the key — so it is
computed. A getter that introduces a name no supertype declares is a payload
member the archetype chose to spell as a getter, which is the long-standing
contract. `_isComputedGetter` now requires `_overridesInheritedGetter`: the body,
and the name already declared by `owner.allSupertypes`.

**GREEN evidence:**

- `dart test test/runtime/hierarchy_resolver_evaluated_test.dart` → `00:31 +45: All tests passed!`
- `dart test test/emission/issue_972_computed_getter_test.dart` → `00:26 +3: All tests passed!`
- `dart analyze --fatal-infos lib/src/parser/hierarchy_resolver.dart` → `No issues found!`

---

## Cycle 3 — a computed getter is a member everywhere it is emitted (review findings on #975)

**Test-first step.** Extended the two mirrored suites BEFORE any production change:

- `zorphy/test/emitters/intent_emitter_test.dart` (pair of `intent_emitter.dart`):
  a hierarchy variant computing an ancestor's `carrier`.
- `zorphy/test/emission/issue_972_computed_getter_test.dart`: two fixtures whose
  computed getters OVERRIDE an inherited interface getter (the narrowed rule of
  Cycle 2) — `_memberCollisionShape` (a value and an entity root computing
  `lenses`/`descriptor`) and `_computedKeyShape` (an entity root whose principal
  key is computed) — asserting the registry names move to their next candidates,
  the archetype base carries the computed key's type, and the composed surfaces
  analyze clean.

**RED evidence** (with `zorphy/lib` reverted to the pre-fix head, the final
fixtures unchanged):

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart test/emission/issue_972_computed_getter_test.dart`
  → `Some tests failed.` (exit 1), 4 failing tests:
  - `a variant's computed getter overrides its ancestor`:
    `Expected: contains '@overrideStringgetcarrier=>\'express\';'`
    `Actual: '…classExpressShippingIntentimplementsZorphyIntentBase,ShippingIntent{ExpressShippingIntent();…}'`
    (the getter is absent, so the leaf has no concrete `carrier`).
  - `computed getter names are excluded from registry collision sets`:
    `Expected: contains 'staticconstAccountLenseslensesView=AccountLenses();'`
    `Actual: '…finalclassAccount…staticconstAccountLenseslenses=AccountLenses();staticconstZorphySingleKeyDescriptor<Account>descriptor=_AccountDescriptor._();…intgetlenses=>1;intgetdescriptor=>2;…'`
    (static and instance members share a name).
  - `a computed principal key keeps its type` and the probe test:
    `Bad state: Counter principalKey "keyId" names no visible field; the
    resolver reports ZORPHY_E001 before emission` (entity_descriptor_generator).

**GREEN step.** Implemented (smallest change set):

- `zorphy/lib/src/emitters/intent_emitter.dart`: `_classSpec` emits
  `node.computedGetters` verbatim (`@override` when a transitive ancestor
  declares the name); `_descriptorFieldName` counts computed names.
- `zorphy/lib/src/emission/lens_emitter.dart`: `_registryFieldName` counts
  computed names of the node and its ancestors.
- `zorphy/lib/src/emission/entity_descriptor_generator.dart`:
  `_descriptorFieldName` counts computed names; `_buildDescriptorClass` accepts
  a computed principal key (its write bridge degrades to the entity itself,
  since it has no `copyWith` slot).
- `zorphy/lib/src/emission/polymorphic_class_emitter.dart`: `_rootBaseNames`
  counts computed names; `_principalKeyType` resolves the key nearest-first
  across stored fields AND computed getters.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart test/emission/issue_972_computed_getter_test.dart`
  → `00:46 +15: All tests passed!`, including the probe's
  `dart analyze --fatal-infos` over the composed libraries.
- `dart test -j 2 test/emission/issue_972_computed_getter_test.dart --name 'a computed principal key keeps its type'`
  → `+1: All tests passed!`

---

## Cycle 4 — the emitter's own sweep was never grading it (six survivors, 35 → 32 mutants)

**RED evidence.** A whole-file sweep of `lib/src/emitters/intent_emitter.dart`
under the shipped `mutation-scope.xml` graded **35 mutants, 29 killed, 6
undetected (17.14%, quality B)**:

```
cd zorphy && dart run mutation_test -f all -o /tmp/ie-verdict /tmp/ie-scope2.xml
→ Mutations 35 · Detected 29 · Undetected 6 · Undetected% 17.14% · Quality B
```

| Line | Survivor | Why it survived |
| --- | --- | --- |
| 308 ×2 | `if (descriptorFieldName != null)` → `== null`, `!(…)` | the descriptor-name guard has no assertion |
| 342 ×2 | `if (getter.returnType != null)` | the guard is equivalent — `refer` of an absent type is what the mutant would need |
| 345 | `if (inheritedNames.contains(getter.name))` → negated | **this cycle's rule** had no assertion of its own |
| 596 | `_typeKey` regex `\s+` → `\s-` | the fold is unobservable at both call sites |

Root cause, rule 13: `test/runtime/intent_emitter_evaluated_test.dart` — the file
written to grade this emitter from the runtime suite (#883) — carries
`@Tags(['analyzer'])`, and the cheap leg runs `--exclude-tags analyzer` while the
analyzer leg named three unrelated files. The file ran in neither leg, so the
scope graded the emitter against a suite that never touched it.

**GREEN step.**

- `zorphy/mutation-scope.xml`: the analyzer leg now names
  `test/runtime/intent_emitter_evaluated_test.dart`.
- `zorphy/lib/src/emitters/intent_emitter.dart`: the equivalent-mutant guard
  around `m.returns` is gone (the return type it references is already
  required), and `_typeKey` is deleted — both producers of a dedupe key answer
  one normalised spelling (a hierarchy parent is a clean name, a declared
  interface is `NamedType.toSource()`, which drops interstitial whitespace), so
  the emitted text is its own key and the fold was dead code hiding a mutant.
- `zorphy/test/runtime/intent_emitter_evaluated_test.dart`: two tests added — an
  intent whose payload claims both registry names emits no descriptor field, and
  a computed getter that overrides an inherited member carries `@override`.

**GREEN evidence.**

- `cd zorphy && dart test test/runtime/intent_emitter_evaluated_test.dart test/emitters/intent_emitter_test.dart`
  → `00:16 +17: All tests passed!`
- Each survivor re-applied by hand (`/tmp/prove_kills.py`), the suite run against
  it: `KILLED 308 == null`, `KILLED 308 negate`, `KILLED 348 negate`; the 342
  pair and 596 no longer exist as mutants, the code that carried them does not.
- `cd zorphy && dart run zuraffa_mutation_gate:zmutation_gate --run /tmp/ie-scope3.xml --out /tmp/ie-verdict3`
  → `Mutations 32 · Detected 32 · Undetected 0 · Undetected% 0.00% · Quality A · 0:20:55`
