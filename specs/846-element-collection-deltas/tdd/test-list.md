# Test list — 846: element-level collection deltas + `applyIfPresent`

Outer (acceptance) behaviors first, then the inner units each one needs.
`zorphy/test/runtime/collection_element_delta_test.dart` owns the delta +
element-pointer behaviors; the patch slice owns the regressions.

| # | Behavior | Kind | File |
|---|---|---|---|
| 1 | One changed element of 200 encodes exactly one op | outer (AC 2) | `collection_element_delta_test.dart` |
| 2 | A middle removal of 200 is one op, not a replacement | outer (AC 2) | same |
| 3 | An insertion addresses the inserted and the shifted elements | outer | same |
| 4 | A gone + a changed element diff as one removal plus one upsert | outer | same |
| 5 | A reorder upserts the moved elements | inner (`diffKeyed` branches) | same |
| 6 | `diffKeyed(x, x)` is the canonical empty delta | outer (AC 1) | same |
| 7 | Content-equal lists carry no op | outer (AC 1) | same |
| 8 | An element delta round-trips `jsonEncode` → `listDelta` | outer (AC 2) | same |
| 9 | A removal op carries `index` + `key` on the wire | inner | same |
| 10 | An unknown op kind is a violation, never a silent drop | inner | same |
| 11 | An unkeyed upsert/remove addresses its index | inner (`_elementPointer`) | same |
| 12 | `updateAt`/`removeAt`/`append` pointers | inner | same |
| 13 | Ops compare by value | inner (`==`/`hashCode`) | same |
| 14 | An upsert that appends keeps later indexes legal | inner (wire length tracking) | same |
| 15 | A removal shrinks the length a later index is checked against | inner | same |
| 16 | An upsert without a value is a violation | inner | same |
| 17 | An element that fails to decode fails the whole delta | inner (all-or-nothing) | same |
| 18 | A keyed map edit addresses the entry; a replacement the map | outer (AC 3) | same |
| 19 | A carried delta addresses each touched element on the patch | outer (AC 1) | same |
| 20 | A whole-list replacement addresses the field itself | outer (AC 3) | same |
| 21 | A carried map delta addresses each touched entry | outer | same |
| 22 | Two deltas on different elements compose with no conflict | outer (AC 3) | same |
| 23 | The same element conflicts | outer (AC 3) | same |
| 24 | A whole-list replacement conflicts with an element edit | outer (AC 3) | same |
| 25 | An empty patch returns the target itself | outer (AC 1) | same |
| 26 | A non-empty patch applies | outer (AC 1) | same |

## Mutation survivor round (shards 5 and 0, 4 undetected → 0)

| ID | Behavior | Test | State |
|----|----------|------|-------|
| M1 | Two removals with the same index and key but a different runtime type (a covariant argument) are not equal | `zorphy/test/runtime/list_patch_op_survivors_test.dart` (`a covariant type argument makes the runtime types unequal`) | green |
| M2 | Two removals at the same index with different keys are not equal, and a keyed removal differs from an unkeyed one | same file (`same index, different key is not a match`) | green |
| M3 | Index, value and key each reach `ListUpsert.hashCode`, and equal ops hash equally | same file (`index, key and value each reach the hash`) | green |
| M4 | An appending upsert grows the bound a later index is checked against, so the following `removeAt` stays in range | same file (`an appending upsert grows the bound a later index is checked against`) | green |

## #1001 round — typed entity patches carry the deltas

| # | Behavior | Kind | File |
|---|---|---|---|
| 27 | One changed price on 200 keyed offers encodes exactly one `ListUpsert` | outer (AC 1) | `zorphy/test/runtime/patch_collection_delta_test.dart` |
| 28 | `apply` reproduces the next entity exactly | outer (AC 2) | same |
| 29 | `fromWire(toWire())` round-trips the delta | outer (AC 2) | same |
| 30 | `invert` restores the previous entity | inner | same |
| 31 | `changedPaths` names `/offers/offer-42`, not `/offers` | outer (AC 3) | same |
| 32 | Two cross-element deltas compose with no conflict | outer (AC 4) | same |
| 33 | Two deltas on the same element conflict on `/offers/offer-42` | outer (AC 4) | same |
| 34 | A whole-list replacement conflicts with an edit beneath it | outer (AC 4) | same |
| 35 | Map deltas on different keys compose; the same key conflicts | outer (AC 4) | same |
| 36 | The golden pins a keyed-list delta and an unkeyed-list replacement | outer (AC 5) | `zorphy/test/golden/patch_golden_test.dart` |
| 37 | `PatchValue.delta` carries, reports and composes a delta | inner | `zorphy_annotation/test/patch_collections_test.dart` |
| 38 | `mapElements` / `mapEntries` preserve steps while transforming values | inner | same |
| 39 | The patch matrix covers both collection wire shapes | inner | `zorphy/test/release/wire_capability_matrix_test.dart` |
