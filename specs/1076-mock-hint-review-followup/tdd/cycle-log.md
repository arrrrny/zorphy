# Cycle Log — 1076: review findings on PR #1074

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-13. Issue: arrrrny/zorphy#1076.

---

## Cycle 1 — the Set branch forwards the depth expression

**Test-first step.** Wrote `zorphy/test/emission/mock_fixture_emitter_test.dart`
BEFORE the emitter change: one leaf entity carrying `List<List<Child>>`,
`Set<List<Child>>` and `Map<String, List<Child>>`, with `Child` named as a known
contract. `samplePatch()` is emitted with the literal depth `1` (it has no
`depth` parameter), so every collection branch must emit `depth: 1`.

**RED evidence:**

- `cd zorphy && dart test -j 2 test/emission/mock_fixture_emitter_test.dart`
  → `00:00 +0 -4: Some tests failed.`
  - `samplePatch has no depth parameter, so no branch names depth + 1`:
    expected no `depth + 1`, actual
    `patch = patch.withFromSet({ [?ChildMockData.maybeSingle(seed: 0, depth: depth + 1)], });`
  - `the Set branch keeps the literal depth`: expected `depth: 1` in the
    `withFromSet` statement; the List and Map statements already carried it.

**GREEN step.** `mock_fixture_emitter.dart` `_structuredSeed`: the `Set<T>`
fallback now calls `_elementSeed(..., depthExpression: depthExpression)`, as the
List and Map branches already did.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/mock_fixture_emitter_test.dart`
  → `00:00 +4: All tests passed!`

---

## Cycle 2 — `@ZorphyMock(example:)` lowers to Dart literals, and a non-literal never aborts resolution

**Test-first step.** Wrote
`zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` BEFORE the
parser change: scalar / list / set / map / nested examples, an enum constant
example, an enum constant plus a usable preset, and a collection holding an
enum constant.

**RED evidence:**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolve_phases_test.dart`
  → `00:11 +1 -7: Some tests failed.`
  - `an enum constant leaves the example absent` and
    `a usable preset survives the unsupported example`:
    `FormatException: Not an instance of literal.` at
    `package:zorphy/src/parser/hierarchy_resolver/resolve_phases.dart 437:19 _mockHint`.
  - `a list example decodes its elements`: expected `[7, 8]`, actual a list of
    `DartObjectImpl` elements (same for set, map, nested, and a collection
    holding `Tier.free`).

**GREEN step.** `resolve_phases.dart` `_mockHint`: the example is lowered by
`_lowerConstant(ConstantReader)`, which recurses into list/set elements and map
keys/values; a `FormatException` for a non-literal drops the example and keeps
the preset. A hint left with neither preset nor example is still dropped.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolve_phases_test.dart`
  → `00:10 +8: All tests passed!`

---

## Cycle 3 — mirrored coverage for the sources PR #1074 changed

**Test-first step.** PR #1074 changed six behaviour-bearing sources; three had
no mirrored asserting test. Added `node_reader_test.dart`,
`resolve_phases_test.dart` (cycles 1–2 above) and
`mock_fixture_emitter_test.dart` (cycle 1 above), and extended the existing
`archetype_parser_test.dart`, `polymorphic_ir_test.dart` and
`archetype_composer_test.dart` mirrors with the `@ZorphyMock` surface.

The #1074 behaviour itself already landed, so this cycle backfills the mirror
rather than re-proving it (AGENTS.md rule 9: the PR that touches an unpaired
source is the one that un-grandfathers it).

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/node_reader_test.dart`
  → `00:07 +9: All tests passed!`
- `cd zorphy && dart test -j 2 test/parser/archetype_parser_test.dart test/parser/polymorphic_ir_test.dart`
  → `00:25 +35: All tests passed!`
- `cd zorphy && dart test -j 2 -N "ZorphyMock hints are lifted" test/emission/archetype_composer_test.dart`
  → `00:05 +2: All tests passed!`
- `cd zorphy && dart test -j 2` over the twelve touched/related mock and parser
  suites
  → `00:45 +100: All tests passed!`

---

## Cycle 4 — review follow-up: non-finite doubles are dropped, string examples keep their value

**Test-first step.** Extended the two mirrored tests BEFORE the fix:

- `zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart`:
  `double.nan` and `[double.infinity]` examples leave the example absent, a
  finite `1.5` still lowers.
- `zorphy/test/emission/mock_fixture_emitter_test.dart`: a `$` example and a
  backslash example emit raw literals that read back unchanged, an ordinary
  string stays a plain literal.

**RED evidence:**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolve_phases_test.dart test/emission/mock_fixture_emitter_test.dart`
  → `00:13 +14 -4: Some tests failed.`
  - `double.nan leaves the example absent`: Expected: null, Actual: `<NaN>`
  - `double.infinity inside a collection drops the whole example`:
    Expected: null, Actual: `[Infinity]`
  - `a dollar sign is emitted as text, not an interpolation` and
    `a backslash is preserved`: emitted `'$missing'` / `'a\nb'` instead of
    raw literals (the generated library would not compile / would seed a
    different value).

**GREEN step.**

- `resolve_phases.dart` `_lowerConstant`: a double that is not finite throws
  `FormatException`, so `_mockHint` drops the example (the preset, if any,
  still applies) exactly as it does for any other non-literal.
- `mock_fixture_emitter.dart` `_scalarLiteral`: strings go through
  `_stringLiteral`, which asks code_builder for `raw: true` escaping when the
  value contains `$` or `\`; ordinary strings keep plain escaping.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolve_phases_test.dart test/emission/mock_fixture_emitter_test.dart`
  → `00:15 +18: All tests passed!`
- `cd zorphy && dart test -j 2` over the five related mock/parser suites
  (`issue_1073_mock_hint_seed`, `issue_821_nested_contract_mock_seed`,
  `composite_key_mock_seed`, `archetype_composer`, `node_reader`)
  → `00:45 +19: All tests passed!`
- `cd zorphy && dart analyze <four touched Dart files>` → `No issues found!`
- `cd zorphy && dart format --set-exit-if-changed <four touched Dart files>`
  → `0 changed`
