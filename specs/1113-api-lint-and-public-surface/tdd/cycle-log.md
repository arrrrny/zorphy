# TDD Cycle Log — Issue #1113

Append-only evidence for the `zorphy_annotation/lib/**` and `zorphy/lib/**`
changes carried by `feat/issue-1113`.

---

## Cycle 1 — RED: the strict annotation options find 18 diagnostics

**Test-first step.** `zorphy_annotation/analysis_options.yaml` was added with
the generator package's strict language modes and correctness lints before any
source was touched. The existing suite was already green, so the new gate is
exactly the new diagnostics.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart analyze`
  → `18 issues found.`, excerpt:
  - `error - lib/src/archetype_bases.dart:86:27 - The argument type 'dynamic' can't be assigned to the parameter type 'Function'. - argument_type_not_assignable`
  - `error - lib/src/archetype_bases.dart:213:27 - The argument type 'dynamic' can't be assigned to the parameter type 'Function'. - argument_type_not_assignable`
  - `error - lib/src/zorphy_query_predicates.dart:113:58 - The operands of the operator '||' must be assignable to 'bool'. - non_bool_operand`
  - `error - lib/src/zorphy_query_predicates.dart:456:49 - The operands of the operator '&&' must be assignable to 'bool'. - non_bool_operand`
  - `error - lib/src/zorphy_query_predicates.dart:457:49 - The operands of the operator '&&' must be assignable to 'bool'. - non_bool_operand`
  - `warning - lib/src/zorphy_entity_descriptor.dart:28:59 - The generic type 'ZorphyEntityBase<dynamic>' should have explicit type arguments but doesn't. - strict_raw_type` (also 170:13, 190:62)
  - `warning - test/zorphy_index_test.dart:7:20 - The type argument(s) of the constructor 'ZorphyIndex' can't be inferred. - inference_failure_on_instance_creation` (also 8, 15, 16, 20)
  - `info - lib/src/archetype_bases.dart:79:16 - Method invocation or property access on a 'dynamic' target. - avoid_dynamic_calls` (also 206:16, patch_base.dart:180:36)
  - `info - lib/src/query/sort.dart:26:5 - Local variables should be final. - prefer_final_locals` (also 27:5)

**GREEN step.** The guarded legacy-member lookups are typed `Function` and the
deliberate dynamic getter is the one documented `ignore`; the `||`/`&&`
operands are promoted through locals; `ZorphyEntityBase` is written
`ZorphyEntityBase<Object?>`; the index test passes explicit `<Object>` type
arguments; `valA`/`valB` are `final`; the `Function` invocation goes through
`Function.apply`.

**GREEN evidence.**

- `cd zorphy_annotation && dart analyze`
  → `Analyzing zorphy_annotation... No issues found!`
- `cd zorphy_annotation && dart test -j 2`
  → `00:09 +259: All tests passed!`

The migrator options were added in the same change and the package already
analyzed clean: `cd zorphy_migrator && dart analyze` →
`Analyzing zorphy_migrator... No issues found!`; `dart test -j 2` →
`02:45 +158: All tests passed!`.

---

## Cycle 2 — the public-API golden and the exported-surface leaks

**RED evidence (pre-change tree, read from the committed golden):**

- `git show HEAD:zorphy/api.txt | grep -n non-public`
  → `1044:  ContractTestAstEmitter (non-public)`,
  `1046:  ZorphyContractExtractor (non-public)`,
  `1048:  ZorphyNodeIr (non-public)`
- the same file listed
  `VersionChecker.onClientClosed (static getter …, visible for testing)` and
  its setter, the deprecated `alwaysThrows` / `checked` meta constants, and
  `WireKind` came from `export 'src/emission/wire_kind.dart'` in
  `zorphy/lib/zorphy.dart`.

**GREEN step.** The contract builder's injection parameters were removed (the
types stay private fields), `PluginContext.fromNode` moved to a non-exported
`src/` library as `pluginContextFromNode`, the version-checker seam moved to
`src/cli/services/version_checker_hooks.dart`, the meta re-export hides
`alwaysThrows, checked, required, Required, virtual`, `WireKind` is no longer
barrel-exported (the matrix test imports `src/` directly, and no published
`zuraffa_core` references it), and the JSON converter's `EntityResult` is
`JsonEntityResult`.

**GREEN evidence.**

- `cd zorphy && tool/api_summary_regenerate.sh --check` → exit 0
- `cd zorphy && grep -c non-public api.txt` → `0`
- `cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart`
  → `00:26 +3: All tests passed!`
- the touched slice (contract builder, plugin pipeline, plugin context,
  version checker, json_to_entity, wire matrix)
  → `00:55 +112: All tests passed!`

The two new goldens are `zorphy_annotation/api.txt` and
`zorphy_migrator/api.txt`, each gated by
`test/api_summary_golden_test.dart`:

- `cd zorphy_annotation && dart test -j 2 test/api_summary_golden_test.dart`
  → `00:08 +2: All tests passed!`
- `cd zorphy_migrator && dart test -j 2 test/api_summary_golden_test.dart`
  → `00:32 +2: All tests passed!`

---

## Cycle 3 — emitted `UNNECESSARY_CAST` suppression removed

**RED evidence.** The suppression itself hid the diagnostic; the part header
was the only thing standing between the analyzer and the emitted casts. It was
removed from `_withLintHeader`, then a rich fixture was regenerated through
the real builder and analyzed WITHOUT the package's `**/*.zorphy.dart`
exclusion (a strict probe package: strict casts/raw types/inference +
`avoid_dynamic_calls`).

**GREEN evidence.**

- `cd zorphy && dart run build_runner build --build-filter 'test/audit/**'`
  → generated `test/audit/_golden_matrix_fixtures.zorphy.dart` with header
  `// ignore_for_file: type=lint` only
- the fixture copied into a strict probe package →
  `dart analyze --fatal-infos lib` → `No issues found!`

**Known pre-existing red (not caused by this change).**
`zorphy/test/emission/shared_part_builder_test.dart` — "a library with both
Zorphy and json_serializable writes only .zorphy.dart" fails with
`Could not resolve annotation for 'class Dto'` on a clean `origin/master`
checkout too (verified by stashing this change and rerunning it).

---

## Cycle 4 — RED: the colliding `EntityResult` name, pinned by a test

**Test-first step.** `zorphy/test/api/public_surface_test.dart` names both
results at once: the JSON converter's (prefixed import) and the CLI's (from the
zorphy barrel). It was written and run BEFORE the rename was carried into this
log's tree, against a detached `origin/master` worktree of the same clone.

**RED evidence (command run, output excerpted):**

- `cd <origin/master worktree>/zorphy && dart test test/api/public_surface_test.dart`
  → `00:00 +0 -1: Some tests failed.`, excerpt:
  ```
  Failed to load "test/api/public_surface_test.dart":
  test/api/public_surface_test.dart:14:25: Error: Method not found: 'JsonEntityResult'.
      final parsed = json.JsonEntityResult('Product', const [], const []);
                          ^^^^^^^^^^^^^^^^
  ```

**GREEN step.** `zorphy/lib/json_to_entity.dart` declares `JsonEntityResult`
(and its `nested` list) instead of a second `EntityResult`.

**GREEN evidence.**

- `cd zorphy && dart test test/api/public_surface_test.dart`
  → `00:00 +1: All tests passed!`

---

## Cycle 5 — RED: the remaining emitted `unnecessary_cast` and the non-callable legacy member

**Test-first step.** The review of PR #1126 found that the composed `$`-bearing
fixture still emitted one `unnecessary_cast` (the resolver's nested lens arm
cast `value` even though the lens generic already carries the target), that the
dollar test's "compiles clean" assertion tolerated warnings, and that a legacy
part whose member exists but is not callable escapes the guarded lookup as a
bare `TypeError`. The dollar test was made strict and the annotation test's
non-callable cases added BEFORE the two sources were fixed.

**RED evidence (commands run against the unfixed sources, output excerpted):**

- `cd zorphy && dart test test/emission/dollar_field_name_escape_test.dart`
  → `00:14 +2 -1: Some tests failed.`, excerpt:
  ```
  Expected: <0>
    Actual: <2>
  Analyzing emitted.dart...

  warning - emitted.dart:194:54 - Unnecessary cast. Try removing the cast. - unnecessary_cast

  1 issue found.
  ```
- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart`
  → `00:00 +11 -2: Some tests failed.`, excerpt:
  ```
  Which: threw _TypeError:<type 'int' is not a subtype of type 'Function' in type cast>
        stack package:zorphy_annotation/src/archetype_bases.dart 80:40  ZorphyIntentDigestCall.intentDigest
        which is not an instance of 'UnsupportedError'
  ```

**GREEN step.** `json_pointer_emitter._body` passes `value` (already `$target`)
to the nested rebuild instead of `value as $target`, and
`archetype_bases.dart` catches `TypeError` beside `NoSuchMethodError` for the
guarded lookup (both digest and wire paths), keeping the readable
"regenerate its .zorphy.dart part" message for a non-callable member.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/dollar_field_name_escape_test.dart test/runtime/json_pointer_emitter_test.dart test/generation/issue_230_v3_lenses_e2e_test.dart`
  → `01:56 +12: All tests passed!`
- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart`
  → `00:00 +14: All tests passed!`
- `cd zorphy_annotation && dart analyze` → `No issues found!`
