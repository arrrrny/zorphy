# TDD Cycle Log — 846: element-level collection deltas + `applyIfPresent`

Scope: the patch algebra in `zorphy_annotation/lib/src/` —
`patch.dart` (algebra, ops, `diffKeyed`, element pointers), `patch_base.dart`
(element-pointer folding) and `patch_wire.dart` (`upsert`/`remove` decode).
The typed-patch emitter half of the issue is part 2 (see `spec.md`).

## Cycle 1 — RED: the API the acceptance names does not exist yet

The test file is written first, against the contract in the issue, and run
before a single line of the implementation exists:

```bash
cd zorphy
dart test -j 2 test/runtime/collection_element_delta_test.dart
```

**RED evidence:**

```text
Error: The method 'applyIfPresent' isn't defined for the type '_OffersPatch'.
  Try correcting the name to the name of an existing method, or defining a
  method named 'applyIfPresent'.
  identical(const _OffersPatch.empty().applyIfPresent(target), target),
Error: Couldn't find constructor 'ListPatchDelta.diffKeyed'.
  _OffersField.offers: ListPatchDelta.diffKeyed<Offer>(
00:00 +0 -1: Some tests failed.

Failing tests:
  test/runtime/collection_element_delta_test.dart: loading test/runtime/collection_element_delta_test.dart
```

  → loader failure (`00:00 +0 -1: Some tests failed`):

The two missing members are exactly the two the issue adds to the public patch
surface (`applyIfPresent`) and to the collection algebra (`diffKeyed`), so the
red is the issue's own API gap, not an incidental compile error.

## Cycle 2 — GREEN: algebra, ops, wire

Implementation in the same order the acceptance reads: `applyIfPresent` on the
algebra extension beside `changedPaths` (the other new member the issue names
lives there too), the element pointers on both deltas, the folding in
`PatchBase.changedPaths`, then `ListUpsert`/`ListRemove` +
`diffKeyed` + the wire codec arms:

```bash
cd zorphy
dart test -j 2 test/runtime/collection_element_delta_test.dart
```

**GREEN evidence:**

```text
00:00 +0: ListPatchDelta.diffKeyed one changed element of 200 encodes exactly one operation
00:00 +1: ListPatchDelta.diffKeyed a removal in the middle of 200 is one operation, not a replacement
00:00 +2: ListPatchDelta.diffKeyed an insertion addresses the inserted and the shifted elements
00:00 +3: ListPatchDelta.diffKeyed a gone and a changed element diff as one removal plus one upsert
00:00 +4: ListPatchDelta.diffKeyed a reorder upserts the moved elements and nothing else
00:00 +5: ListPatchDelta.diffKeyed the same list instance is the canonical empty delta
00:00 +6: ListPatchDelta.diffKeyed content-equal lists carry no op
00:00 +7: element delta wire round-trips through jsonEncode and listDelta
00:00 +8: element delta wire a removal op carries its key and index on the wire
00:00 +9: element delta wire an unknown op kind is a violation, never a silent drop
00:00 +10: element ops outside a keyed diff an unkeyed upsert and removal address their index
00:00 +11: element ops outside a keyed diff a positional edit and a tail append are pointers too
00:00 +12: element ops outside a keyed diff ops compare by value
00:00 +13: decoding element ops an upsert that appends keeps later indexes legal
00:00 +14: decoding element ops a removal shrinks the length a later index is checked against
00:00 +15: decoding element ops an upsert without a value is a violation
00:00 +16: decoding element ops an element that fails to decode fails the whole delta
00:00 +17: map delta pointers a keyed edit addresses the entry, a replacement the whole map
00:00 +18: PatchBase element pointers a carried delta addresses each touched element
00:00 +19: PatchBase element pointers a whole-list replacement addresses the field itself
00:00 +20: PatchBase element pointers a carried map delta addresses each touched entry
00:00 +21: three-way merge of element deltas different elements compose with no conflict
00:00 +22: three-way merge of element deltas the same element conflicts
00:00 +23: three-way merge of element deltas a whole-list replacement conflicts with an element edit
00:00 +24: applyIfPresent an empty patch returns the target itself
00:00 +25: applyIfPresent a non-empty patch applies
00:00 +26: All tests passed!
```

The laws the issue asks for, pinned one per test: `diff(a, a).isEmpty` (the
identical fast path), exactly one op for a single changed element of 200, one op
for a middle removal (the positional `diff` cannot express it and falls back to
`replaceAll`), disjoint element deltas composing with no conflict, the same
element conflicting, a whole-list replacement conflicting with an element edit,
and the delta surviving a `jsonEncode`/`jsonDecode` hop through
`ZorphyPatchWire.listDelta`.

## Cycle 3 — the surrounding patch surface is untouched

The three changed sources are shared by every patch path, so the whole patch
slice was re-run — not just the new file:

```bash
cd zorphy
dart test -j 2 test/runtime/patch_base_evaluated_test.dart \
  test/runtime/patch_algebra_evaluated_test.dart \
  test/runtime/patch_wire_primitives_evaluated_test.dart \
  test/runtime/nested_and_collection_patch_test.dart \
  test/runtime/collection_element_delta_test.dart \
  test/runtime/polymorphic_patch_test.dart \
  test/runtime/polymorphic_patch_wire_test.dart \
  test/runtime/intermediate_patch_test.dart
```

**GREEN evidence:**

```text
00:03 +153: All tests passed!
```

---

## Mutation survivor round — four undetected mutants in the element deltas

`mutation_gate_shards (5)` graded shard 5 at **198 mutants, 195 killed, 3
undetected**, and `(0)` graded shard 0 at **274 mutants, 273 killed, 1
undetected**. All four belong to this PR's element-level ops:

```text
survived  ../zorphy_annotation/lib/src/patch.dart       Line486_builtin.op.eq_0
survived  ../zorphy_annotation/lib/src/patch.dart       Line488_builtin.op.eq_0
survived  ../zorphy_annotation/lib/src/patch.dart       Line459_builtin.function.arg3_1
survived  ../zorphy_annotation/lib/src/patch_wire.dart  Line453_builtin.arith.add_0
```

`zorphy/test/runtime/list_patch_op_survivors_test.dart` pins them. Three were
arms the existing fixtures structurally could not reach:

- `ListRemove.runtimeType`: the old cases compared a removal with a removal of
  the same type, so the comparison was always true. The kill uses covariance —
  `ListRemove<int>` IS a `ListRemove<num>`, so the `is` check alone would call
  them equal and only the runtimeType comparison separates them.
- `ListRemove.key`: the old case compared two removals with different INDEXES,
  which short-circuits before the key is read. The kill holds the index fixed and
  varies the key, including keyed vs unkeyed.
- `ListUpsert.hashCode` argument: a single-argument mutation only shows if each
  argument reaches the hash, so every axis (index, value, key) is asserted
  separately against a fixed base, plus equal ops hashing equally.
- `patch_wire` known length: both existing bound tests took the `index <
  knownLength` branch, so the `+ 1` an APPEND must perform was never observed.
  The kill appends at the end and then addresses the new last index with
  `removeAt`, which is in range only if the bound grew.

**RED then GREEN, per mutant.** Each mutation was applied at its exact line, the
survivor test run against it, and the source restored:

```text
patch486_runtimeType   KILLED     (covariant argument, same index and key)
patch488_key           KILLED     (same index, different key)
patch459_arg0          KILLED     (hash argument 0 replaced by 1)
patch459_arg1          KILLED     (hash argument 1 replaced by 0)
patch459_arg2          KILLED     (hash argument 2 replaced by 0)
wire453_add            KILLED     (`+ 1` → `- 1` on the appended bound)
```

GREEN (targeted + no-regression):

```text
$ dart test -j 2 test/runtime/list_patch_op_survivors_test.dart \
    test/runtime/collection_element_delta_test.dart \
    test/runtime/patch_wire_evaluated_test.dart
00:00 +48: All tests passed!
```

## Cycle 3 — #1001: the TYPED polymorphic patch carries collection deltas

The Deltas exist (cycle 2) but `PolymorphicPatchEmitter` still carried every
collection as one `PatchValue.set`, so an entity patch for one changed offer of
200 re-sent all 200. The tests were written first: the annotation round
(`PatchValue.delta`, `mapElements`/`mapEntries`) and the emitted-patch round
(200 offers, one price changed).

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test test/patch_collections_test.dart`
  → `00:00 +0 -1: Some tests failed.`; excerpt:
  - `Error: The method 'compose' isn't defined for the type 'PatchValue<List<int>>'.`
  - `Error: No named parameter with the name 'onDelta'.`
- Regenerating the golden contract from the emitter produced invalid Dart:
  `line 292, column 475 ... Expected an identifier.` (a join added a second
  comma) and `The class 'ListPatchDelta' doesn't have a constructor named
  'diffKeyed'` (a static method is not a named constructor).
- `cd zorphy && dart test test/golden/polymorphic_patch_golden_test.dart`
  → analyzing the emitted collision fixture failed:
  `Local variable 'next' can't be referenced before it is declared.` (the new
  diff local shadowed the `next` parameter for a field named `next`).
- `cd zorphy && dart test test/runtime/patch_collection_delta_test.dart`
  → `Expected: empty Actual: Set:['/offers']`: `conflictingPaths` read the
  `changedPaths` EXTENSION, which is statically bound inside the extension and
  never saw the patch's element-level instance member.

**GREEN step.** `changedPaths` moved onto the `ZorphyPatch` interface (so
dispatch is virtual), `PatchValue.delta` folds through `diff`/`apply`/`compose`/
`invert`/`toWire`/`fromWire`, the two delta `map*` helpers encode elements, and
`NameTypeClassComment.elementKey` carries the element's principal-key member
from the composer.

**GREEN evidence:**

- `cd zorphy_annotation && dart test -j 2 test/patch_collections_test.dart test/patch_primitives_test.dart test/patch_wire_review_fixes_test.dart`
  → `00:01 +76: All tests passed!`
- `cd zorphy && dart test -j 2 test/golden/patch_golden_test.dart test/golden/polymorphic_patch_golden_test.dart test/runtime/patch_collection_delta_test.dart test/runtime/nested_and_collection_patch_test.dart test/runtime/patch_algebra_property_test.dart test/runtime/polymorphic_patch_wire_test.dart test/runtime/patch_wire_evaluated_test.dart test/runtime/enum_collection_patch_wire_test.dart test/emission/patch_three_way_merge_test.dart`
  → `00:18 +126: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:27 +9: All tests passed!`
- `cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart`
  → `00:55 +3: All tests passed!`

## Cycle 4 — #1009 review fixes

The automated review of #1009 found the delta algebra correct but the
emitted-patch text pins stale, a composite principal key unusable as a
`diffKeyed` identity, a whole-list cast on a narrowed leaf field, and two
stale doc comments. The existing evaluated-emitter suite was the RED: it
pins the emitted fragments, and the PR changed them without updating it.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `Some tests failed.` with 11 failures, among them:
  - `diff identical fast path returns the canonical empty patch`:
    `Expected: true Actual: <false>` (expected `var changes = DocPatch();`)
  - `scalar fields compare with !=, collections with content equality`
  - `diff changed fields rebuild through the fluent builder`
  - `fromWire (concrete) Map fields decode with mapValue + decodeKey/decodeValue`
  - `root diff builds the SHARED patch with per-field change locals`
  - `root diff method itself carries every field arg`: `Expected: <2> Actual: <1>`
- Guard RED (the guard reverted, the new composer tests run):
  - `composite-key element list keeps the wholesale replacement`
    → `Expected: contains 'PatchValue<List<Item>>.set(next.items)'`
  - `non-JSON-native principal key keeps the wholesale replacement` → same.
- Narrowed-cast RED (the emitter fix reverted):
  - `narrowed delta-capable field converts element-wise, not by a whole-list cast`
    → `Expected: true Actual: <false>` (the emitted `as List<PuppyLeg>`).

**GREEN step.** The evaluated assertions pin the new shape
(`final patch_<member> = … ? PatchValue… : const PatchValue….unchanged();`,
`return <Patch>(…: patch_<member>);`, the delta decode IIFE);
`ArchetypeComposer._elementKeyFor` returns `principalKey` only for a single
JSON-native key field; a narrowed collection delta is converted with
`List<Sub>.from(…)` / `Map<K2, V2>.from(…)` instead of a whole-collection
cast; and the two stale emitter docs describe the delta paths.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/runtime/polymorphic_patch_emitter_evaluated_test.dart test/emission/archetype_composer_test.dart`
  → `00:15 +127: All tests passed!`
- `cd zorphy && dart test -j 2 test/golden/patch_golden_test.dart test/golden/polymorphic_patch_golden_test.dart test/runtime/patch_collection_delta_test.dart test/runtime/nested_and_collection_patch_test.dart`
  → `00:12 +183: All tests passed!`
- `cd zorphy_annotation && dart test -j 2 test/patch_collections_test.dart test/patch_primitives_test.dart`
  → `00:00 +65: All tests passed!`
- `dart analyze lib` → `No issues found!` in both packages.
