# Issue #1275 — nested index paths, field wire options, generic arg lowering

Feature: `@ZorphyIndex.path(['current.observedAtMillis'])` validates nested
`@ZorphyValue` getter chains and emits `ZorphyField` descriptors with RFC 6901
pointers; `@ZorphyField(includeIfNull:, unknownEnumValue:)` is honored by
`BoundaryCodecEmitter`; `@ZorphyUnion` redirecting factories lower `$`-prefixed
type names inside generic arguments.

All commands were run in the `/var/tmp/issue-1275-e99136dc-a369-4dfd-b172-102f7916fe62`
clone of `arrrrny/zorphy` on `feat/issue-1275`.

---

## Cycle 1 — RED: annotation options and nested path index

Tests added first in `zorphy_annotation/test/zorphy_field_test.dart` and
`zorphy/test/emission/zorphy_index_emission_test.dart`.

**RED evidence (commands run):**

```
$ cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart
  test/zorphy_field_test.dart: Error: No named parameter with the name 'includeIfNull'.
  test/zorphy_field_test.dart: Error: Member not found: 'ZorphyIndex.path'.
  test/zorphy_field_test.dart: Error: The getter 'paths' isn't defined for the type 'ZorphyIndex<Object?>'.
  → 00:00 +0 -1: Some tests failed.

$ cd zorphy && dart test -j 2 test/emission/zorphy_index_emission_test.dart
  → 00:00 +5 -1: a nested path component emits a ZorphyField for the full pointer [E]
  Bad state: Listing index names "current.observedAtMillis", which is not a visible field; the resolver reports ZORPHY_E007 before emission
  → 00:00 +5 -1: Some tests failed.
```

The failing assertions pin the missing annotation API and the emitter's
top-level-only field lookup.

## Cycle 2 — GREEN: implementation

Added `includeIfNull`/`unknownEnumValue` to `ZorphyField` and
`ZorphyIndex.path`/`paths` to `ZorphyIndex`; lowered `@ZorphyField` options
through `ZorphyFieldIr` and `BoundaryField` into `BoundaryCodecEmitter`
(`toWire` omission, `ZorphyPatchWire.enumByName` fallback in tolerant mode);
read `@ZorphyIndex.path` in `ArchetypeParser`, validated nested `@ZorphyValue`
getter chains in `HierarchyResolver` and `ProjectValidator`, and emitted
nested `ZorphyField` descriptors in `<Entity>Indexes`.

**GREEN evidence (commands run):**

```
$ cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart
+60: All tests passed!

$ cd zorphy && dart test -j 2 test/emission/zorphy_index_emission_test.dart
+6: All tests passed!

$ cd zorphy && dart test -j 2 test/emission/issue_1275_index_field_union_test.dart
+1: All tests passed!
```

The end-to-end probe compiles the generated part with
`dart analyze --fatal-infos` and executes `dart run` to assert the nested
range predicate, `includeIfNull: false` omission, tolerant enum fallback vs
strict violation, and `DocumentLink.followUp({required List<SlotBinding> slots})`.

---

## Cycle 3 — default values lower their generic type arguments

`_splitParams` (called by the union root factory emitter) routes a default
value through the token-aware `_rewriteVariants` instead of splicing it
verbatim.

**RED evidence (commands run):**

```
$ cd zorphy && dart test -j 2 test/emission/union_root_factories_and_statics_test.dart --plain-name '#1275'
  Expected: contains 'List<SlotBinding> slots = const <SlotBinding>[]'
    Actual: '... factory DocumentLink.followUp({ List<SlotBinding> slots = const <$SlotBinding>[], String label = r\'$raw\', }) ...'
  → 00:00 +1 -2: Some tests failed.
```

**GREEN evidence (commands run):**

```
$ cd zorphy && dart test -j 2 --timeout 10m test/emission/polymorphic_class_emitter/variant_factories_test.dart test/api/api_summary_golden_test.dart test/emission/union_root_factories_and_statics_test.dart
  → +29: All tests passed!

$ cd zorphy_annotation && dart test -j 2 test/api_summary_golden_test.dart
  → +2: All tests passed!
```

## Cycle 4 — the `paths` member shadowed a downstream extension (base red, #1281)

`ZorphyIndex` gained an instance field `paths`. The published
`zuraffa_core 8.0.0-dev.61` extends `ZorphyIndex` with an extension member of
the same name (`Set<String> get paths`), and in Dart an instance member
shadows an extension member: the published downstream stopped compiling,
which made `master` red and blocked every open PR's merge task.

**RED evidence (command run, output excerpted):**

```
$ bash scripts/check_downstream_compat.sh
check_downstream_compat: candidate zorphy_annotation 3.11.1 does NOT compile zuraffa_core 8.0.0-dev.61 (pub.dev)
~/.pub-cache/hosted/pub.dev/zuraffa_core-8.0.0-dev.61/lib/src/durable/store/zfa_store_indexes.dart:376:11: Error: The argument type 'List<String>?' can't be assigned to the parameter type 'Set<String>'.
    index.paths,
          ^
Bad state: Generating kernel failed!
```

**GREEN step.** The field is `nestedPaths`; the archetype parser reads
`nestedPaths` off the const annotation object; the annotation's own test and
the `api.txt` golden follow.

**GREEN evidence (commands run):**

```
$ bash scripts/check_downstream_compat.sh
OK: candidate zorphy_annotation 3.11.1 compiles zuraffa_core 8.0.0-dev.61 (pub.dev)
wire contracts: OK
OK: candidate zorphy 3.11.1 emitter smoke generated, analyzed and wire-checked zuraffa_core-shaped archetypes
→ exit 0

$ cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart
→ +62: All tests passed!
$ cd zorphy && dart test -j 2 --timeout 120s test/emission/issue_1275_index_field_union_test.dart test/parser/archetype_parser_test.dart
→ +20: All tests passed!
```
