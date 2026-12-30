# TDD cycle-log — #1451 cross-emitter parity gaps

Feature: `arrrrny/zorphy` issue #1451 — close the cross-emitter parity gaps
between the boundary codec, the polymorphic patch envelope, the mock fixture
emitter and the intent emitter. Six items; each landed as a red→green cycle.

The gate (`scripts/tdd_artifact_gate.sh`) requires, for every `zorphy/lib` /
`zorphy_annotation/lib` change in this PR, a RED record added here: a
`**RED evidence**` marker, the failing `dart test` command, and the failure
output. Both records below are real captured runs; the GREEN column is the
same command after the fix.

---

## Item 1/2/3/5 — restore of the emitter parity fixes lost from the tree

Before this PR the branch tip's six emitter files matched `origin/master`
(the fixes lived only in `f550c18e`/`b8dac05e` and had been dropped from the
tree), so the prior #1451 regression tests ran against unfixed emitters.

**RED evidence (command run before restoring the six files from `b8dac05e`):**

```
$ dart test -j 2 \
    test/emission/issue_1451_parity_test.dart \
    test/emission/issue_1451_collections_test.dart \
    test/emission/diag6_1451_test.dart
...
00:57 +2 -7: Some tests failed.
  → +0 -7  seven prior #1451 parity/collections/diag6 tests red on the unfixed emitters

  test/emission/issue_1451_collections_test.dart: _nestedSetDecode nullable enum (#1451)
    Expected: true  Actual: <false>
    List<Set<MyEnum?>> must decode the nullable enum element by name with a null
    short-circuit (not a reified as). Unfixed tree emits _boundaryAs<MyEnum?>.

  test/emission/issue_1451_collections_test.dart: unknownEnumValue propagation (#1451)
    Expected: true  Actual: <false>
    ... must fall an unrecognized member back to MyEnum.unknown instead of a
    violation. Output: BOUNDARY_ERR

  test/emission/issue_1451_parity_test.dart: corruptMaps wireKey (#1451)
    Expected: true  Actual: <false>
    corruptMaps() must corrupt the WIRE key "wireKey". Output: NO_WIREKEY_CORRUPTION

  test/emission/issue_1451_parity_test.dart: Map<MyEnum,int> seeding (#1451)
    Expected: true  Actual: <false>
    ... must seed a non-empty map with an enum key. Output: MAP_IS_EMPTY

  test/emission/issue_1451_parity_test.dart: IntentEmitter includeIfNull (#1451)
    Expected: true  Actual: <false>
    ... must omit the key when null. Output: INCLUDES_NULL_KEY

  test/emission/issue_1451_parity_test.dart: copyWith sentinel (#1387)
    Expected: true  Actual: <false>
    the interface must widen ... Unfixed tree types it as the narrowed Inner? maybe.
```

**GREEN (same command after restoring the six files from `b8dac05e`):**

```
$ dart test -j 2 \
    test/emission/issue_1451_parity_test.dart \
    test/emission/issue_1451_collections_test.dart \
    test/emission/diag6_1451_test.dart
00:55 +7: ... includeIfNull omits a null key in toWire()
01:00 +8: ... copyWith sentinel widens the interface ... (#1387)
01:09 +9: All tests passed!
```

---

## Item 4 — patch emitter Set encode null-safety / sorted encode

Before the fix, the new Set-encode arm passed a nullable
`this.x.valueOrNull?.map(...)` into `List<Object?>.of(...)` and appended a
`..sort()` cascade, neither of which is null-safe — the matrix's generated
patch program failed to compile.

**RED evidence (command run before the wire_stage_encode.dart fix):**

```
$ dart test -j 2 test/release/wire_capability_matrix_test.dart \
    --name "patch envelope honors the matrix"
...
generated program failed:
.dart_tool/zorphy_316_nested_patchWCUXNY/program.dart:350:23: Error: The
argument type 'Iterable<Object?>?' can't be assigned to the parameter type
'Iterable<Object?>'.
   this.prices.valueOrNull?.map((element) => element.toWire()),
               ^
00:03 +0 -1: Some tests failed.
  → +0 -1  the generated patch program failed to compile (nullable Iterable<Object?>? into List.of)
```

**GREEN (same command after the fix — nullable sets use a null-safe chain for
non-sortable elements and an IIFE that returns null/sorts for sortable ones;
`List<Object?>.of` always receives a non-null iterable and no cascade is
applied to a nullable target):**

```
$ dart test -j 2 test/release/wire_capability_matrix_test.dart \
    --name "patch envelope honors the matrix"
00:06 +1: All tests passed!
```

---

## Item 6 — wire codec table violation-preserving decode + mode/maxDepth

Already committed as `3e3886f5` before this PR; re-verified green here:

```
$ dart test -j 2 test/emission/wire_codec_table_emitter_test.dart
00:36 +7: All tests passed!

$ cd zorphy_annotation && dart test -j 2 test/wire_codec_table_test.dart
00:00 +11: All tests passed!
```

---

## Review-fix round — qualified enum fallback identity + generic nullable copyWith widening

Two late CodeRabbit findings on `#1507` (`eb2f678d`, review at 20:39Z):

- `_fallbackForEnumType` / `_enumFallbackFor` stripped the import prefix from
  the `unknownEnumValue` qualifier while `enumType` retained it, so `p.Tier`
  with `unknownEnumValue: p.Tier.unknown` lost its fallback and
  `Map<Tier, p.Tier>` could forward `p.Tier.unknown` onto the local `Tier` key.
  Both helpers now compare the complete resolved enum identity.
- `class_members_copy_with.dart` widened a nullable type-parameter field
  (`List<T>?`) to `Object? = _sentinel` in the public interface while a generic
  child stayed `List<T>?`; the nullable-widening guard now excludes
  type-parameter fields. The carrier sentinel is unchanged.

**RED evidence (command run before the three lib fixes):**

```
$ dart test -j 2 \
    test/emission/boundary_codec_emitter/decode_test.dart \
    test/emission/boundary_codec_emitter/decode_collections_test.dart \
    test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart \
    test/emission/intent_emitter/class_members_copy_with_test.dart
...
00:08 +25 -6: Some tests failed.

Failing tests:
  test/emission/boundary_codec_emitter/decode_collections_test.dart: ... List<Set<p.ProbeTier?>> matches its qualified enum fallback
  test/emission/boundary_codec_emitter/decode_test.dart: a Map of a local and a prefixed same-named enum sends the fallback only to the prefixed enum
  test/emission/boundary_codec_emitter/decode_test.dart: a prefixed enum field matches its qualified fallback identity
  test/emission/intent_emitter/class_members_copy_with_test.dart: a generic nullable type-parameter field is not widened to Object?
  test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart: a Map of a local and a prefixed same-named enum sends the fallback only to the prefixed enum
  test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart: a prefixed enum field receives its qualified fallback
```

The pre-fix interface line for `$BoxIntent<T>` was
`BoxIntent<T> call({Object? label = _sentinel});`; it is now
`BoxIntent<T> call({List<T>? label});`.

**GREEN (same four files after the fix):**

```
$ dart test -j 2 \
    test/emission/boundary_codec_emitter/decode_test.dart \
    test/emission/boundary_codec_emitter/decode_collections_test.dart \
    test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart \
    test/emission/polymorphic_patch_emitter/method_helpers_test.dart \
    test/emission/intent_emitter/class_members_copy_with_test.dart
00:08 +36: All tests passed!
```

Supporting slices: emission regression slice `+29: All tests passed!`,
`wire_capability_matrix_test` `+14: All tests passed!`, and
`zorphy_annotation` `wire_codec_table_test` + `patch_wire_test`
`+17: All tests passed!`; `dart analyze` on the touched files reports
`No issues found!`.