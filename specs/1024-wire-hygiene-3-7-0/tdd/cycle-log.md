# TDD Cycle Log — 1024: wire completeness + Layer 0 hygiene for 3.7.0

Scope: `zorphy/lib/src/emission/wire_kind.dart` and
`zorphy/lib/src/emission/boundary_codec_emitter.dart` (`Set<T>` boundary
codec), `zorphy/lib/src/canonical_json.dart` (`dynamic` removed from the
canonical intent allowlist), `zorphy/pubspec.yaml` + `zorphy/lib/src/helpers.dart`
(quiver/dartx removal), and the v2-residue deprecations in
`zorphy_annotation/lib/src/{List_E,opt,patch,merge_mode}.dart` +
`zorphy/lib/src/merge/merge_orchestrator.dart`.

`zorphy/test/release/wire_capability_matrix_test.dart` is the oracle for the
wire behavior (AGENTS.md rule 5): a field kind's behavior is asserted there
once, across every consumption path.

## Cycle 1 — RED: `Set<T>` has no boundary bucket

The matrix's `Set<T>` row moves its boundary cell from `Omitted` to
`Enforced`, and the generated boundary program gains real `Set` fields: a
`Set<String>` and a `Set<AccountTier>`, decoded from `['b', 'a', 'b']`, with
assertions for tolerant dedup, a sorted non-growable `toWire()`, strict
`duplicateElement` at `/names[1]`, and an omitted-key constructor default.

Against the unfixed boundary classifier, `Set<T>` falls through to the scalar
`is`-test: `_boundaryAs<Set<String>>` rejects the JSON array, so the
well-formed payload does not decode.

**RED evidence (command run, output excerpted):**

- `dart test test/release/wire_capability_matrix_test.dart -j 1 -n "boundary codec honors the matrix|constructor defaults honor the matrix|matrix is the contract"` → `00:19 +7 -2: Some tests failed.`

```bash
$ dart test test/release/wire_capability_matrix_test.dart -j 1 -n "boundary codec honors the matrix|constructor defaults honor the matrix|matrix is the contract"
00:11 +5 -1: boundary codec honors the matrix every Enforced boundary kind round-trips through real emitted code [E]
  Expected: <0>
    Actual: <255>
  generated program failed:

  Unhandled exception:
  Bad state: FAILED: a well-formed scalars payload decodes
  #0      check (program.dart:366:19)
  #1      main (program.dart:394:3)

00:19 +7 -2: Some tests failed.

Failing tests:
  test/release/wire_capability_matrix_test.dart: boundary codec honors the matrix every Enforced boundary kind round-trips through real emitted code
  test/release/wire_capability_matrix_test.dart: constructor defaults honor the matrix (#1018) every defaulted kind decodes with its key omitted
```

## Cycle 2 — GREEN: `_Shape.set` in the boundary classifier

- `_classify` resolves `Set<E>` to `_Shape.set` with the element type and its
  element shape; `_shapeOfType` recognizes a nested `Set<…>` too.
- `_decodeSet` reuses the element loop of `_decodeList` over `_boundaryList`,
  but adds through the emitted `_boundarySetAdd` helper: `Set.add` returns
  `false` exactly on a duplicate, so strict mode records
  `FieldViolation(code: 'duplicateElement')` at the element pointer while
  tolerant mode keeps the original dedup semantics.
- `toWire` emits `List<Object?>.of(…, growable: false)` (a raw `Set` throws
  `JsonUnsupportedObjectError`), sorted for primitive/enum elements so the
  canonical JSON digest is identical across hosts and runs.
- `WireKind.set` joins `boundaryClassifiedKinds`, so the matrix drift gate now
  sees the boundary branch.

**GREEN evidence:**

- `dart test test/release/wire_capability_matrix_test.dart -j 1 -n "boundary codec honors the matrix|constructor defaults honor the matrix|matrix is the contract"` → `01:07 +9: All tests passed!`

## Cycle 3 — RED: `dynamic` is a canonical intent type

`zorphy/test/runtime/canonical_json_survivors_test.dart` asserts
`hasCanonicalJsonForm('dynamic')` is `false`, and
`zorphy/test/validator/archetype_validator_test.dart` asserts an
`@ZorphyIntent` field typed `dynamic` is flagged `ZORPHY_E004`. Both fail on
the base allowlist, which still lists `dynamic`.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/runtime/canonical_json_survivors_test.dart test/validator/archetype_validator_test.dart` → `00:04 +17 -2: Some tests failed.`

```bash
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart test/validator/archetype_validator_test.dart
00:03 +11 -2: ZORPHY_E004 (intent field not encodable) flags a dynamic-typed @ZorphyIntent field as non-canonical (#1024) [E]
  Expected: true
    Actual: <false>

00:04 +17 -2: Some tests failed.

Failing tests:
  test/runtime/canonical_json_survivors_test.dart: hasCanonicalJsonForm (L36) a non-canonical type is rejected, never negated into acceptance
  test/validator/archetype_validator_test.dart: ZORPHY_E004 (intent field not encodable) flags a dynamic-typed @ZorphyIntent field as non-canonical (#1024)
```

## Cycle 4 — GREEN: `dynamic` rejected at generation time

`canonicalJsonTypeNames` no longer carries `dynamic`, so both the Layer 0
validator and the generation-time `HierarchyResolver` reject it (fleet rule
ZFA011), and the doc comment records why.

**GREEN evidence:**

- `dart test -j 2 test/runtime/canonical_json_survivors_test.dart test/validator/archetype_validator_test.dart` → `00:06 +19: All tests passed!`

## Cycle 5 — dependency removal (quiver / dartx)

`quiver` had zero imports in `zorphy/lib/`; `dartx` had exactly one, the
`firstOrNullWhere` call in `helpers.dart`, replaced by a plain loop. Both are
removed from `zorphy/pubspec.yaml`, and `dart pub get` drops them (and their
transitive-only packages) from both committed lockfiles.

**Evidence:**

- `dart test -j 2 test/runtime/helpers_evaluated_test.dart` → `00:00 +79: All tests passed!`

## Cycle 6 — v2-residue deprecations (no behavior change)

`@Deprecated(... Will be removed in 3.9.0.)` on `List_E`, `Opt`,
`OptExtension`, the legacy `Patch<T>`, `MergeMode` and `MergeOrchestrator`;
the annotation barrel exports only the libraries not already reachable
through `zorphy.dart`. Tests that intentionally exercise the legacy surface
carry `ignore_for_file: deprecated_member_use`, so
`dart analyze --fatal-infos` stays clean without weakening the annotation to
silence the analyzer.

**Evidence:**

- `dart analyze --fatal-infos` (touched paths) → `No issues found!`
- `dart test -j 2 test/runtime/list_e_evaluated_test.dart test/runtime/opt_evaluated_test.dart test/runtime/patch_algebra_evaluated_test.dart test/runtime/merge_orchestrator_test.dart test/merge_test.dart test/merge_public_api_test.dart` → all passed.

## Cycle 7 — review fixes: nested `Set` symmetry, `bool`/`Uri` ordering, canonical-JSON depth

The #1032 review found that a nested `Set` element was converted to a list on
encode but decoded with `_boundaryAs<Set<T>>` (a JSON array is never a `Set`),
that a nullable `Set` element emitted `List.of(e)` on a nullable `e` (a
compile error), that `bool` was missing from the deterministic sort (and is
not `Comparable`), that `Uri` reached the default `..sort()` although it is not
`Comparable`, and that `hasCanonicalJsonForm` only checked the outer type name
(`List<dynamic>` was accepted).

**RED evidence:**

- `dart test -j 1 -n "nested Set elements round-trip" test/emission/boundary_codec_emitter_test.dart` → `00:08 +0 -1: ... [E]` / `main.dart:304:38: Error: The argument type 'Set<String>?' can't be assigned to the parameter type 'Iterable<Object?>'.` / `Some tests failed.`

## Cycle 8 — GREEN: nested `Set` decode/encode, sort allowlist, recursive canonical JSON

- `_nestedSetDecode` reuses the field-level loop: normalize the element to a
  list (accepting an in-memory `Set` too), decode each entry to `T`, add
  through `_boundarySetAdd` (tolerant dedup, strict `duplicateElement`), and
  re-point the enclosing assignment at the decoded set.
- `_encodeElement` maps a nested `Set` element through the same conversion a
  field uses (enum name, ISO DateTime, widened `num`) and guards a nullable
  `Set` with `e == null ? null : …`.
- `_setSortComparator` returns an explicit comparator for `bool`, keeps the
  default sort for the `Comparable` primitives, and no longer sorts raw `Uri`.
- `hasCanonicalJsonForm` recurses into type arguments, rejects `dynamic`
  anywhere, requires a `String` `Map` key, and decides `Object` explicitly
  (a JSON value in a value position, rejected as the field's own type).

**GREEN evidence:**

- `dart test -j 2 test/emission/boundary_codec_emitter_test.dart test/runtime/canonical_json_survivors_test.dart test/release/wire_capability_matrix_test.dart` → `00:20 +21: All tests passed!`
- `dart test -j 2 test/validator/archetype_validator_test.dart test/generation/polymorphic_intent_digest_test.dart test/runtime/intent_digest_evaluated_test.dart` → `00:15 +45: All tests passed!`

## Cycle 9 — review fixes: nested wire-type classification (#1035 / PR #1036)

The #1036 review found four gaps in the nested-wire fix. A generic wire type
(`Box<TaskStatus>`) was recorded with its type arguments and classified as a
node even though the node paths cannot forward the per-type-parameter codecs a
generic leaf needs (`Box<T>.fromWire` is not valid Dart). A nullable element
(`List<TaskStatus?>`) missed the lookup because the resolver records the
`?`-stripped name while the element spelling keeps it. A name-only `fromWire`
match accepted non-wire types (`ZorphyFilter<T>` declares a static `fromWire`
with a different signature). And the golden test pre-filled
`wireElementTypes`, bypassing the parser logic it protects.

**RED evidence:**

- `dart test -j 2 test/emission/generic_boundary_codec_test.dart test/parser/hierarchy_resolver_test.dart` → `00:17 +20 -2: Some tests failed.`
  - `Expected: not contains 'Box<TaskStatus>'` / `Actual: Set:['Box<TaskStatus>', 'TaskStatus']` (`hierarchy_resolver_test.dart 394:9`)
  - `golden: a nullable nested wire element decodes through its codec fromWire names the codec without the nullable suffix [E]`

**GREEN evidence:**

- `dart test -j 2 test/emission/generic_boundary_codec_test.dart test/parser/hierarchy_resolver_test.dart` → `00:16 +22: All tests passed!`
- `dart analyze lib/src/parser/hierarchy_resolver.dart lib/src/emission/boundary_codec_emitter.dart test/emission/generic_boundary_codec_test.dart test/parser/hierarchy_resolver_test.dart` → `No issues found!`
