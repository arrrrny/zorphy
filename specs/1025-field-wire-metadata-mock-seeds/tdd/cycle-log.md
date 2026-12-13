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

## Cycle 3 — Review-fix round on PR #1061

Review findings were resolved after the code above landed (test-after for this
round; the failing behaviours were reproduced by the reviewer, not re-run red
here first).

**Fixes.**

- `PolymorphicPatchEmitter._concreteFromWire` no longer references the
  undeclared `<name>Value` local for an ignored field (it emits
  `const PatchValue<T>.unchanged()`), and `changedPaths` skips ignored fields.
- `HierarchyResolver` rejects duplicate wire keys per node (`ZORPHY_E008`) and
  honors `@JsonKey(ignore: true)` (first-party `@ZorphyField` wins).
- `EntityFieldsGenerator` forwards `wireName:` / `ignore:` to the runtime
  `ZorphyField` descriptor, and the descriptor's `jsonKey` doc states the real
  default (`''` in the annotation form, resolved by the generator at runtime).
- The parser fixture deletes its `test/.resolver_1025_tmp` parent.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/issue_1025_field_wire_metadata_test.dart`
  → the emitted patch with an ignored field analyzes cleanly (`+4: All tests passed!`,
  `dart analyze --fatal-infos` on the emitted source).
- `cd zorphy && dart test -j 2 test/parser/issue_1025_field_wire_metadata_test.dart test/runtime/issue_1025_field_wire_metadata_runtime_test.dart`
  → `+9: All tests passed!`
- `cd zorphy && dart test -j 2 test/runtime/hierarchy_resolver_evaluated_test.dart`
  → `+46: All tests passed!`
- `cd zorphy_annotation && dart analyze && dart test -j 2` → `No issues found!`,
  `+254: All tests passed!`
- `cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart test/parser/hierarchy_resolver_test.dart`
  → `+23: All tests passed!`

