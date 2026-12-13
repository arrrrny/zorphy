# TDD Cycle Log — Issue #1076 (`@ZorphyMock` follow-up findings)

Follow-up on the orphaned review findings of `arrrrny/zorphy#1074` (merged;
the fixes round could not land on the closed PR). Four findings were carried:
two functional-correctness defects in the `@ZorphyMock` lowering, one in the
mock seeder's `Set` branch, and the mirrored-test debt of the sources #1074
changed.

## Cycle 1 — RED: the `Set<T>` fallback drops `depthExpression`

**Test-first step.** Added `zorphy/test/emission/mock_fixture_emitter_test.dart`
with an entity field `Set<List<LocalValue>>` (the CONCRETE union root, so
`samplePatch()` has a fluent builder for it) and asserted on the emitted
`samplePatch()` body.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/mock_fixture_emitter_test.dart -j 2`
  → `Expected: contains 'depth: 1'`
  → `Actual: 'ProbeDocPatch samplePatch() {\n'`
  → `Which: does not contain 'depth: 1'`
  → `.dart_tool/mock_fixture_emitter_program_VLEQJB/program.dart:715:56: Error: Undefined name 'depth'.`
  → `[?LocalValueMockData.maybeSingle(seed: 0, depth: depth + 1)],`

The `Set` branch called `_elementSeed` without the `depthExpression` its
`List` and `Map` siblings forward, so `samplePatch()` (literal depth `1`, no
`depth` parameter) emitted `depth: depth + 1` and the generated library did
not compile.

**GREEN step.** Forwarded `depthExpression: depthExpression` in
`MockFixtureEmitter._structuredSeed`'s `Set` branch.

## Cycle 2 — RED: a non-literal example aborts resolution

**Test-first step.** Added
`zorphy/test/parser/hierarchy_resolver/resolve_phases_test.dart` with an enum
field carrying `@ZorphyMock(example: Tier.free)`.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/parser/hierarchy_resolver/resolve_phases_test.dart -j 2`
  → `FormatException: Not an instance of literal.`
  → `package:source_gen/src/constants/reader.dart 170:7  _DartObjectConstant._check`
  → `package:source_gen/src/constants/reader.dart 184:14 _DartObjectConstant.literalValue`
  → `package:zorphy/src/parser/hierarchy_resolver/resolve_phases.dart 437:19 _mockHint`

`ConstantReader.literalValue` throws for a constant it cannot express as a
literal (an enum value), and the exception escaped `_mockHint` and stopped
library resolution.

**GREEN step.** `_mockHint` now lowers the example through `_lowerExample`,
which reports an unsupported constant instead of throwing; the example is
dropped while a usable preset is kept.

## Cycle 3 — RED: collection examples are not lowered

**Test-first step.** The same resolver test asserts the hint's example for
`List<int>`, `Set<int>` and `Map<int, int>` fields, and the emitter test runs a
`HintDoc` library seeded from collection examples.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test test/emission/mock_fixture_emitter_test.dart -j 2`
  → `Expected: contains 'numbers=[7, 8]'`
  → `Actual: 'numbers=[595]\n'`
  → `'tags={282}\n'`
  → `'prices={prices-1: 747}\n'`
  → `'label=plain\n'`

`literalValue` converts only the outermost constant: the elements of a
collection example arrive as analyzer objects, the emitter's kind check
rejects them, and the type-derived seed silently wins. `Map<int, int>`
examples also surfaced a separate, pre-existing `fromWire` key-type defect;
the executed fixture uses `Map<String, int>` so this fix is not measured
through it.

**GREEN step.** `_lowerExample` recurses through list/set elements and map
keys/values before the `ZorphyMock` is created. Scalar examples keep
`literalValue`.

## Cycle 4 — mirrored tests for the #1074 sources

**Test-first step.** Added the missing pairs
`test/parser/hierarchy_resolver/node_reader_test.dart`,
`test/parser/hierarchy_resolver/resolve_phases_test.dart` and
`test/emission/mock_fixture_emitter_test.dart`, and extended the existing
`test/parser/archetype_parser_test.dart`, `test/parser/polymorphic_ir_test.dart`
and `test/emission/archetype_composer_test.dart` mirrors (hint checker,
`mockHint` on the field IR, hint lifting and ambiguity).

**GREEN evidence.**

- `cd zorphy && dart test test/parser/hierarchy_resolver/node_reader_test.dart
  test/parser/archetype_parser_test.dart test/parser/polymorphic_ir_test.dart
  test/emission/archetype_composer_test.dart -j 2`
  → `+45: All tests passed!`

## Validation

- `cd zorphy && dart analyze --fatal-infos <changed files>` → `No issues found!`
- `cd zorphy && dart test -j 2 test/parser test/emission test/release/wire_capability_matrix_test.dart`
  → `+364 -1`. The one failure is
  `test/emission/issue_972_computed_getter_test.dart` (`implements_non_class`
  on generated `collision.dart` / `computed_key.dart`), which fails the same
  way on unmodified `master` in this checkout and is unrelated to this change.
- `bash scripts/tdd_artifact_gate.sh --base origin/master --head HEAD`
  → `tdd_artifact_gate: pass — RED record added with the lib/ change`
