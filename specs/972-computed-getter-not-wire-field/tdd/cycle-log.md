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
