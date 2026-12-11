# TDD Cycle Log — Issue #1002 (collection-enum codecs on the patch wire)

Append-only evidence for the `zorphy/lib/src/emission/polymorphic_patch_emitter.dart`
change carried by `fix/issue-1002`. Companion to the evaluated suite
`zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart`, the runtime
suite `zorphy/test/runtime/enum_collection_patch_wire_test.dart`, the golden
contract `zorphy/test/runtime/fixtures/patch_contract.dart` and the wire matrix
`zorphy/test/release/wire_capability_matrix_test.dart`.

The defect (#313 omission recorded in the matrix): `_encodeValue` and
`_readValue` recursed into `List`/`Map` element types for every kind except an
enum, so a `List<Status>` element was carried as a raw enum instance
(`jsonEncode(toWire())` throws) and decoded through a plain `as<Status>` cast
(a wire name is a `String`, so the decode casts or silently mis-types). The
patch field list also dropped the IR's `isEnum` / `enumElementTypes`, so even
the scalar enum metadata never reached the emitter.

---

## Cycle 1 — RED: evaluated suite fails against the pre-fix emitter

**Test-first step.** The collection-enum assertions were added before
`polymorphic_patch_emitter.dart` was corrected: they pin the emitted fragments
(`element.name`, `value.name`, `enumByName<Status>`, `listValue<Status>`) for
`List<enum>`, `Map<String, enum>`, `Set<enum>`, `Enum?` and one level of
nesting.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/runtime/polymorphic_patch_emitter_evaluated_test.dart -j 2 -N "collection enum wire"`
  → `00:03 +0 -6: Some tests failed.` against the pre-fix emitter; excerpt:
  - `List and Set elements encode by name` — `Expected: true` / `Actual: <false>`
  - `Map values encode by name` — `Expected: true` / `Actual: <false>`
  - `List and Set elements decode through enumByName` — `Expected: true` / `Actual: <false>`
  - `Map values decode through enumByName` — `Expected: true` / `Actual: <false>`
  - `a nullable enum field decodes by name behind the null branch` — `Expected: true` / `Actual: <false>`
  - `nested one level deep still reaches the enum` — `Expected: true` / `Actual: <false>`

**GREEN step.** `NameTypeClassComment` carries `enumElementTypes`; the
composer's `_patchFields` forwards the IR's `isEnum` and `enumElementTypes`;
`_encodeValue`/`_readValue` take the reachable enum names and treat an enum as
a first-class recursive kind on both paths (`enumByName` on decode), with the
encode side null-aware only where the value expression can be null.

**GREEN evidence.**

- `cd zorphy && dart test test/runtime/polymorphic_patch_emitter_evaluated_test.dart -j 2`
  → `00:12 +120: All tests passed!`

## Cycle 2 — the runtime round-trip caught a wire-shape bug

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/runtime/enum_collection_patch_wire_test.dart -N "Set"`
  → `[E] Converting object to an encodable object failed: _Set len:1` from
  `jsonEncode` in `_throughJson`; the first Set encode returned a `Set` on the
  wire, which JSON cannot carry.

**GREEN step.** A Set travels as a List (`map(...).toList()`) and the decode
rebuilds it (`listValue(...)?.toSet()`).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/runtime/enum_collection_patch_wire_test.dart test/golden/patch_golden_test.dart test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `00:23 +129: All tests passed!`

## Cycle 3 — matrix rows migrated from Omitted to Enforced

The `List<enum>` and `Map<String, enum>` patch cells and the `Set<T>` patch
cell are `Enforced` now (they were `Omitted(issue: '#313')` / omission), and
`_checkPatchMatrix` asserts them against the regenerated golden contract,
including the unknown-name `BoundaryErr`.

- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:27 +9: All tests passed!`

## Cycle 4 — an enhanced enum's own `name` member (#1003 review)

`PatchProbeStatus` now declares its own `name` member (`active('A')`,
`paused('P')`), so the fixture is exactly the trap: the generated encode used
the instance member (`element.name`, static type = the concrete enum) while
`ZorphyPatchWire.enumByName` decodes through `candidate.name` on an
`E extends Enum` type variable, which resolves the `EnumName` extension to
the identifier.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/runtime/enum_collection_patch_wire_test.dart`
  → `+0 -5: Some tests failed.`; excerpt
  `Expected: {'all': ['active', 'active']} Actual: {'all': ['A', 'A']}`
  (List, Set, Map-value, Enum? and nested round-trips failed the same way).

**GREEN step.** `_wireEncodeExpression` / `_encodeValue` name an enum through
`EnumName(...).name` explicitly (null-aware where the value expression can be
null), never the instance `.name` member.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/runtime/enum_collection_patch_wire_test.dart test/runtime/polymorphic_patch_emitter_evaluated_test.dart test/golden/patch_golden_test.dart`
  → `+131: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart test/runtime/patch_wire_evaluated_test.dart test/runtime/polymorphic_patch_wire_test.dart test/runtime/nested_and_collection_patch_test.dart test/runtime/patch_algebra_property_test.dart test/emission/patch_three_way_merge_test.dart`
  → `+88: All tests passed!`

The `Map<enum, V>` KEY position is pinned by the same fixture now: a
`Map<PatchProbeStatus, String> statusKeys` field with a runtime round-trip per
member and evaluated assertions for both the encode (`EnumName(key).name`) and
decode (`enumByName<Status>(..., key, keyPath, ...)`) arms.
