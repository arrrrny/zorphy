# TDD Cycle Log — 1357: foreign entity `$` spec decoded as a scalar (boundary codec)

Scope: the boundary codec's wire-element classification for a field typed with
a FOREIGN entity's `$` spec. `node_reader_wire_types.dart` recorded a `$` spec's
clean wire class only for VALUES (`_valueWirePair`/`_samePhaseWireName` are
value-gated), so an entity spec fell through to `null`, the field classified as
`_Shape.scalar`, and the emitted `fromWire` decoded it with a plain
`_boundaryAs<T>` cast that rejects the wire map (arrrrny/zorphy#1357 — the
fetch checkpoint's foreign `$ScrapeTarget` field).

Files:
- `zorphy/lib/src/parser/hierarchy_resolver/node_reader_wire_types.dart` (fix)
- `zorphy/test/parser/hierarchy_resolver/node_reader_wire_types_test.dart` (resolver pair)
- `zorphy/test/emission/issue_1357_foreign_entity_boundary_test.dart` (runtime repro)

## Cycle 1 — RED: a `$` spec of a foreign ENTITY records no wire element

New resolver test (paired with the changed source):

```bash
cd zorphy && dart test test/parser/hierarchy_resolver/node_reader_wire_types_test.dart \
  -n 'a \$ spec of a foreign ENTITY records its clean wire class'
```

The filter is single-quoted so the `\$` reaches `dart test` as a regex escape
for a literal `$`. A double-quoted `-n "a \$ spec..."` would collapse to
`a $ spec...` in Bash — and `dart test -n` treats its value as a regular
expression, so a bare `$` anchors the end of the name and the filter selects
no test (that was the defect in the first draft of this log).

**RED evidence** (with the fix stashed, filtered to the named test — one
test runs and fails):

```text
00:03 +0 -1: a $ spec of a foreign ENTITY records its clean wire class [E]
  Expected: Set:['ForeignEnt']
    Actual: Set:[]
     Which: does not contain 'ForeignEnt'
  → `00:03 +0 -1: Some tests failed.`
```

The full-file run (no filter, same stashed tree) is `00:06 +4 -1: Some tests
failed.` — the four pre-existing #1277 tests pass, the new entity test fails.
The value-only helpers returned `null` for the entity spec, so the field's
`wireElementTypes` was empty and the codec would have emitted a plain cast.

## Cycle 2 — GREEN: the entity spec records its clean wire class

```bash
cd zorphy && dart test test/parser/hierarchy_resolver/node_reader_wire_types_test.dart \
  -n 'a \$ spec of a foreign ENTITY records its clean wire class'
```

  → `00:04 +1: All tests passed!` (the filtered named test, with the fix).

The full-file run (no filter, fix present) is `00:07 +5: All tests passed!`
— all five, incl. the four pre-existing #1277 tests — no drift on the
value/same-phase/refused paths.

## Cycle 3 — RED: the runtime round trip fails on the foreign entity spec field

New runtime test: builds a foreign package (value + entity) and a wallet
hierarchy carrying all four spellings, then round-trips a leaf through the
emitted boundary codec in strict mode.

```bash
cd zorphy && dart test test/emission/issue_1357_foreign_entity_boundary_test.dart
```

**RED evidence** (with the fix stashed):

```text
00:17 +0 -1: a foreign entity spec field decodes through fromWire and round-trips [E]
  Expected: <0>
    Actual: <1>
  ROUNDTRIP_FAIL=/entSpec
  → `00:17 +0 -1: Some tests failed.`
```

The emitted decode plain-cast `$ForeignEnt` and reported a `FieldViolation` at
`/entSpec` — the fetch-checkpoint symptom (`/target` in the real case).

## Cycle 4 — GREEN: the runtime round trip passes and the emit uses fromWire

```bash
cd zorphy && dart test test/emission/issue_1357_foreign_entity_boundary_test.dart
```

  → `00:17 +1: All tests passed!` — the round trip yields `ROUNDTRIP_OK`, and
  the emitted part calls `ForeignEnt.fromWire(` with no `_boundaryAs<ForeignEnt>`
  cast for the spec field.

## Fix

`node_reader_wire_types.dart`: added `_entitySpecWireName`/`_entitySamePhaseWireName`
and wired them into `_wireElementTypes`' fallback chain, so a `$`-spec ENTITY
resolves to its clean generated wire class (which declares the wire contract) and
records that name — the same path the value helpers use. The intent-encodability
callers (`resolver_type_helpers.dart`) are untouched; the refusal stays
fail-closed (nothing is recorded unless the clean class declares the contract or
the library declares the generating part, non-generic).

Matrix slice: `dart test -j 2 test/release/wire_capability_matrix_test.dart`
(run with the change — see the PR body for the final result).
