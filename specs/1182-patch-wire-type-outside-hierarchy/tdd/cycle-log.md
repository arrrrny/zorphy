# Cycle Log — 1182: the patch codec classifies a wire type outside its hierarchy

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-19. Issue: arrrrny/zorphy#1182 (the patch-side remainder of
#1035).

---

## Cycle 1 — a wire type outside the hierarchy is a wire type on the patch too

**Test-first step.** Wrote
`zorphy/test/generation/issue_1182_patch_wire_type_test.dart` BEFORE any
production change. It drives the REAL `zorphySharedPartBuilder` over a fixture
library whose `$Host` entity carries `PriceWire get price;` where `PriceWire`
declares the Zorphy wire contract itself (static `fromWire` returning
`ZorphyBoundaryResult<PriceWire>`, instance `toWire`) and belongs to NO emitted
hierarchy. Asserted: the patch decodes the field through
`PriceWire.fromWire(map).fold<PriceWire?>(` (never
`ZorphyPatchWire.as<PriceWire>(`) and encodes it through `.toWire()` (never the
live object); the boundary codec's `PriceWire.fromWire( map_price, mode: …`
is the control that the fixture is a valid wire type.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/generation/issue_1182_patch_wire_type_test.dart`
  → `00:06 +0 -2: Some tests failed.`
  - decode test: the emitted patch carried
    `final priceDecoded = ZorphyPatchWire.as<PriceWire>( rawValue, '$prefix/price', violations, );`
    and therefore a `BoundaryErr` for `/price` with
    `expected: PriceWire, actual: Map<String, Object?>`.
  - encode test: `if (this.price.isSet) wire['price'] = this.price.valueOrNull;`
    (the live object, which `jsonEncode` cannot spell).
  - control (already green): `PriceWire.fromWire( map_price, mode: mode, depth: depth + 1, maxDepth: maxDepth, ).fold(...)`
    in `Host.fromWire` — the divergence is patch-only, exactly as reported.

**GREEN step.** Implemented (smallest change set):

- `zorphy/lib/src/common/name_type.dart`: `NameTypeClassComment.wireElementTypes`
  (mirrors `enumElementTypes`), so the patch surface receives the per-field set
  the resolver already records.
- `zorphy/lib/src/emission/archetype_composer/node_helpers.dart`: `_patchFields`
  forwards `field.wireElementTypes`.
- `zorphy/lib/src/emission/polymorphic_patch_emitter/wire_stage_encode.dart`:
  `_readValue` / `_encodeValue` take `wireTypes` and route a matching type
  through the SAME arm as a hierarchy node (`fromWire(map)` with re-pathed
  violations on decode, `toWire()` on encode), recursing into collection
  elements, set elements and map values.
- `zorphy/lib/src/emission/polymorphic_patch_emitter/member_stage.dart`:
  `_wireLines` forwards the field's wire types to the delta encode paths.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/generation/issue_1182_patch_wire_type_test.dart`
  → `00:03 +2: All tests passed!`
- `cd zorphy && dart test -j 2 test/emission/polymorphic_patch_emitter_test.dart`
  → `00:01 +13: All tests passed!` (four new #1182 tests: decode, encode, a
  `List<PriceWire>` element, a `Map<String, PriceWire>` value)
- `cd zorphy && dart test -j 2 test/generation/nested_patch_wire_evaluated_test.dart`
  → `00:01 +1: All tests passed!` (the evaluated program now round-trips a
  wire-only field through both codecs, including a re-pathed
  `/price/amount` violation)
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:11 +13: All tests passed!` (the matrix's patch/nested-entity path runs
  the same program, so the row is enforced for the wire-only shape too)
- `cd zorphy && dart analyze <the five touched files>` → `No issues found!`
