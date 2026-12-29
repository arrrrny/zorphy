# TDD Cycle Log — 1449: BoundaryCodecEmitter enhanced-enum `.name` + `Set<T?>` null guard

Scope: `zorphy/lib/src/emission/boundary_codec_emitter/encode.dart` and
`.../encode_typeparams.dart` (the fix);
`zorphy/test/generation/enhanced_enum_name_set_test.dart` (the regression test);
the paired token tests `zorphy/test/emission/boundary_codec_emitter/encode_test.dart`
and `encode_typeparams_test.dart`; the matrix
`zorphy/test/release/wire_capability_matrix_test.dart`.

Bug 1 — four encode sites emitted the enhanced enum's custom `name` FIELD
(`e.name` / `$name.name` / `v?.name`) instead of the constant identifier
(`EnumName(...).name`), so the wire carried a display value and the round-trip
lost the constant. (Same rule #1003 applied to the patch path; #1449 is the
boundary path.)

Bug 2 — the Set field case wrapped a non-nullable `Set<T?>` in a null guard
derived from the ELEMENT nullability (`_strip(type.inner).endsWith('?')`),
emitting `this.tags == null ? null : …` — an `unnecessary_null_comparison`
(and dead code) that fails `dart analyze --fatal-infos`.

## Cycle 1 — RED (unfixed tree, HEAD 5e1673c6)

Both bugs present. Isolated by re-applying one fix at a time:

**RED evidence (commands run, output excerpted):**

- Bug 2 (analyze gate) — the generated boundary `Set<String?>` toWire carried
  the element-derived null guard, so `dart analyze --fatal-infos` reported
  `unnecessary_null_comparison` + `dead_code` at generated line 74 and the test
  failed with no clean-analyze marker:

  ```
  $ dart test test/generation/enhanced_enum_name_set_test.dart
  → 00:01 +0 -1: Some tests failed. (does not contain 'No issues found!')
  ```

- Bug 1 (runtime, with only the Set fix applied so the analyze gate passed) —
  the generated program ran and failed on the enhanced-enum emit:

  ```
  $ dart test test/generation/enhanced_enum_name_set_test.dart
  → Bad state: FAILED: boundary enhanced enum encodes the constant name (got A)
  ```

  The custom `name` field (`'A'`) was emitted instead of the constant
  (`'active'`); the analyze gate was clean in that run, isolating bug 1 to the
  runtime emit.

## Cycle 2 — GREEN (fix landed)

Fix: `EnumName(...).name` at the four sites (encode.dart `_wireExpression`
enumValue, `_encodeElement` enumValue, the nested-set enum element, and
encode_typeparams the type-param fallback) and removal of the
element-nullability Set guard (return `$sorted`).

- `dart test test/generation/enhanced_enum_name_set_test.dart` → `All tests
  passed!` (`dart analyze --fatal-infos` clean on the generated program;
  boundary+patch round-trips; `Set<String?>` round-trips incl. the null
  element).
- `dart analyze --fatal-infos` on the two touched lib files → `No issues
  found!`.
- paired tests `encode_test.dart` + `encode_typeparams_test.dart` (incl. 3 new
  token assertions: enhanced-enum `EnumName`, `Set<String?>` no-guard, and the
  type-param fallback `EnumName(e).name`) → `All tests passed!` (14).
- full matrix `test/release/wire_capability_matrix_test.dart` (with the
  enhanced-enum + `Set<String?>` rows and a constant-name encode check added)
  → `All tests passed!` (15/15), including the strict drift, coverage, and
  #1018 probe-defaults / omitted-key gates.
- `test/emission/boundary_codec_emitter/` (sliced) → `All tests passed!`
  (27 + 9 across chunks).
- patch enhanced-enum regression guards `patch_golden_test.dart` +
  `patch_three_way_merge_test.dart` → `All tests passed!` (21).
- `test/generation/enum_wire_boundary_test.dart` (plain-enum path) → `All
  tests passed!` (1).

Not run here (deferred to the merge gate, which is the fleet's only whole-suite
owner): the full monorepo suite.