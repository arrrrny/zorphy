# TDD Cycle Log — Issue #1025 (Field Wire Metadata & Enum-Collection Mock Seeds)

Append-only evidence for the split portion of `arrrrny/zorphy#1025`
(`@ZorphyField(wireName:, ignore:)`, URI-recognized `@JsonKey(name:)`,
`WireKind.listEnum` / `WireKind.stringKeyEnumMap` mock seeds, and intermediate
patch doc sync), rebased cleanly onto `v3.8.0` (`origin/master`).

Generic `fromWire<T>/toWire + descriptor<T>` is tracked separately in a
follow-up issue because `EntityDescriptorGenerator._emittable` excludes generic
nodes and its `decodeT` signature conflicts with the shipped `ZRP-009` (#272)
generic codec contract.

## Cycle 1 — RED: `ZorphyField` annotation wire metadata (`wireName`, `ignore`)

**Test-first step.** Added `ZorphyField annotation wire metadata (#1025)` in
`zorphy_annotation/test/zorphy_field_test.dart` exercising the annotation form
(`ZorphyField(wireName:, ignore:)`) and `asObject` forwarding against unmodified
`origin/master`.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test test/zorphy_field_test.dart --name "ZorphyField annotation wire metadata"`
  → `test/zorphy_field_test.dart:1109:48: Error: Required named parameter 'name' must be provided.`
  → `test/zorphy_field_test.dart:1117:9: Error: No named parameter with the name 'wireName'.`
  → `test/zorphy_field_test.dart:1129:9: Error: No named parameter with the name 'wireName'.`

**GREEN step.** Added optional `wireName` and `ignore` fields (with defaults
for annotation usage) to `ZorphyField` in
`zorphy_annotation/lib/src/zorphy_field.dart`, forwarded them in `asObject`, and
plumbed `@ZorphyField(wireName:, ignore:)` + URI-recognized `@JsonKey(name:)`
through `ArchetypeParser`, `HierarchyResolver`, `PolymorphicIr`,
`BoundaryCodecEmitter`, `PolymorphicPatchEmitter`, `IntentEmitter`,
`JsonPointerEmitter`, and `EntityFieldsGenerator`, plus `WireKind.listEnum` /
`WireKind.stringKeyEnumMap` seeding in `MockFixtureEmitter`.

**GREEN evidence.**

- `cd zorphy_annotation && dart analyze --fatal-infos && dart test -j 2 test/zorphy_field_test.dart`
  → `No issues found!`
  → `00:00 +55: All tests passed!`

## Cycle 2 — Mutation-scope runtime coverage & release gates

**Verification.** Added pure-unit runtime coverage for patch/intent/pointer/fields/mock
emitters (`zorphy/test/runtime/issue_1025_field_wire_metadata_runtime_test.dart`)
and resolver coverage (`zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart`),
removed unreachable `if (field.ignore) return '';` inside
`PolymorphicPatchEmitter._wireLines`, and ran format, analyze, API golden,
wire-capability matrix, lockstep consumer, version sync, and TDD gate checks.
