# TDD Cycle Log — master green at 3.5.0 (release preparation)

Append-only evidence for the `zorphy/lib/**` change that makes master green so
3.5.0 can be published. Issue context: #1001/#1009 (element-level collection
deltas), #846 (pointer-token conflicts), #996/#997/#1006 (indexes, typed
composite principal keys), #802/#803 (one pointer literal per field), #368
(zero-`StringBuffer` emission), #807 (api.txt golden), #999 (root changelog).

`zorphy_annotation` 3.5.0 is already published, so the version numbers were
fixed when this cycle started; nothing here re-bumps them.

Two of the failures are SOURCE defects the pins caught, and six are stale
pins/goldens that lag a reviewed feature. Both kinds are recorded: the source
defect gets a RED→GREEN cycle, the stale pin states which feature moved it.

---

## Cycle 1 — `changedPaths` and `decodeKey` re-emitted a field's pointer literal

`test/runtime/json_pointer_emitter_test.dart` pins the #802/#803 dedup: a
composed library carries exactly ONE `'/id'` literal per field. The #1001
element pointers added a second site (the patch's `changedPaths`) and the #997
typed-identity work added a third (the descriptor's `decodeKey`/`validateKey`
violation paths), so the composed output carried three.

**RED evidence.** Against the unfixed tree:

- `cd zorphy && dart test test/runtime/json_pointer_emitter_test.dart`
  → `00:13 +473 -1: JsonPointerEmitter pointer constants (arrrrny/zorphy#802) a composed field owns exactly ONE pointer literal (#802, #803) [E]`
  — `Expected: <1>  Actual: <3>` at
  `test/runtime/json_pointer_emitter_test.dart 205:7`.

The literal sites, from the composed `$Product` library:

```
13:  static const String idPointer = '/id';                  ← the declaration
198:      paths.add(pointer.isEmpty ? '/id' : '/id$pointer');  ← patch changedPaths
550:          path: '/id',                                   ← descriptor decodeKey
```

**GREEN step.** Both consumers now reference the constant the entity class
declares, through the allocation `JsonPointerEmitter.pointerConstNames`
publishes:

- `zorphy/lib/src/emission/polymorphic_patch_emitter.dart` — `emitStandalone`,
  `emitRoot`, `emitSubtypePatch` and `emitIntermediatePatch` (and the
  `build*Class` they wrap) take the node's `pointerConstNames`, and
  `_changedPathsGetter` emits `Product.idPointer` /
  `'${Product.idPointer}$pointer'` instead of a fresh literal.
- `zorphy/lib/src/emission/entity_descriptor_generator.dart` — the generator
  takes the same allocation; `_pointerOf` renders `<Entity>.<field>Pointer` in
  `decodeKey`'s and `validateKey`'s `FieldViolation.path` (still a const
  expression, so `const FieldViolation(…)` stays const).
- `zorphy/lib/src/emission/archetype_composer.dart` — passes the allocation to
  the descriptor generator and to every patch emission, per node.
- `zorphy/lib/src/emission/entity_descriptor_generator.dart` — the same file
  also drops the `StringBuffer` in `_indexIdentifier` (constitution §3.1 /
  #368): the identifier is folded from a list of words, byte-identically.
- The pairs those two sources owe (rule 9): `test/emission/
  polymorphic_patch_emitter_test.dart` (new — the patch emitter had no
  mirrored pair) pins the constant on all four `emit*` paths plus the
  literal fallback and the per-field degradation, and
  `test/emission/entity_descriptor_generator_test.dart` gains the
  `decodeKey`/`validateKey` constant-vs-literal cases. The composer's pair
  (`test/emission/archetype_composer_test.dart`) gains the composed assertion
  that one field carries one literal.

**GREEN evidence.**

- `cd zorphy && dart test test/runtime/json_pointer_emitter_test.dart`
  → `00:06 +7: All tests passed!`
- `cd zorphy && dart test test/audit/source_emitter_stringbuffer_audit_test.dart`
  → `00:00 +20: All tests passed!`
- `cd zorphy && dart test test/emission/dollar_field_name_escape_test.dart`
  → `00:08 +3: All tests passed!` (the composed `$`-bearing library still
  compiles clean under `dart analyze --fatal-infos`)

---

## Cycle 2 — the patch emitter's evaluated pins lag #1009

`test/runtime/polymorphic_patch_emitter_evaluated_test.dart` pins the emitted
fragments a mutation rule flips. #1009 replaced `diff`'s `var changes = …` /
`changes = changes.withX(…)` accumulator with per-field
`final patch_<member> = <cond> ? PatchValue.set|delta(…) : const
PatchValue.unchanged()` locals (a collection field must be able to carry a
delta, which the fluent builder cannot express), and made a map field decode
both a whole map and a delta.

**RED evidence.** Eleven pins still described the pre-#1009 emission:

- `cd zorphy && dart test test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `00:04 +30 -11: Some tests failed.` — `diff identical fast path returns the
  canonical empty patch` (`Expected: true  Actual: <false>`, line 489),
  `diff scalar fields compare with !=, collections with content equality` (497),
  `diff changed fields rebuild through the fluent builder` (531),
  `Map fields decode with mapValue + decodeKey/decodeValue` (609),
  `root diff builds the SHARED patch with per-field change locals` (745),
  `helpers collection types are List/Map/Set with any nullability` (1336),
  `leafNames.isEmpty branch …` (1633), `diff != arms for scalar fields` (1653),
  `root diff emits one change local per field` (1872),
  `root diff emits one args entry per field` (2051), `root diff method itself
  carries every field arg` (2167).

**GREEN step.** Each pin now names the SAME mutation in the #1009 shape — the
comparison operator, the collection branch, the `set`/`delta` choice, the args
list and the arg count all stay pinned:

- `zorphy/test/runtime/polymorphic_patch_emitter_evaluated_test.dart`.

**GREEN evidence.**

- `cd zorphy && dart test test/runtime/polymorphic_patch_emitter_evaluated_test.dart`
  → `00:04 +121: All tests passed!`

---

## Cycle 3 — stale release artifacts after the reviewed feature work

Six failures were artifacts, not behaviour: `api.txt` had not been regenerated
since 3.3.9 (#807), the README/guide install snippets still advertised
`^3.3.9`, the root CHANGELOG had no entry for 3.4.0 or 3.5.0 (#999), the
dependency-constraint record still pinned `zorphy_annotation: ^3.3.9`, the
dollar-escaping test still pinned the composite key as a MAP literal (it is a
typed record since #997 — the string-literal key moved to the descriptor's
`encodeKey`), and the class-name gate scan (~430 `awk` forks) could outrun the
30 s test timeout under the merge gate's parallel run.

**RED evidence.**

- `cd zorphy && dart test test/api/api_summary_golden_test.dart`
  → `00:25 +0 -1: the committed api.txt is the API this tree generates [E]`
  (`packageVersion … = '3.3.9'` versus the tree's `'3.5.0'`).
- `cd zorphy && dart test test/release/release_artifacts_test.dart`
  → `00:00 +0 -1: every install snippet advertises the version being released [E]`.
- `cd zorphy && dart test test/release/root_changelog_test.dart`
  → `00:00 +1 -1: every package version has a root entry [E]` (`Expected:
  contains '3.5.0'`).
- `cd zorphy && dart test test/release/dependency_constraints_unchanged_test.dart`
  → `00:00 +0 -1: zorphy and zorphy_annotation pin the 3.0.0 dependency
  constraints [E]`.
- `cd zorphy && dart test test/emission/dollar_field_name_escape_test.dart`
  → `00:10 +0 -1: the emitted literals carry the escaped form [E]`.

**GREEN step.**

- `zorphy/api.txt` — regenerated with `tool/api_summary_regenerate.sh`; the
  diff is version strings only, so no exported declaration moved.
- `README.md`, `zorphy/README.md`, `zorphy_annotation/README.md`,
  `website/src/content/docs/guides/intro.md` — install snippets `^3.5.0`.
- `CHANGELOG.md` — root entries for 3.5.0 and 3.4.0, newest first.
- `zorphy/test/release/dependency_constraints_unchanged_test.dart` — the record
  moves with the pin to `^3.5.0`.
- `zorphy/test/emission/dollar_field_name_escape_test.dart` — the composite-key
  pin names the descriptor's `encodeKey` map (the only string-literal key slot
  left after #997 made the identity a record).
- `scripts/check_class_names.sh` — ONE `awk` pass over the collected file list
  instead of one per file: identical verdicts, 10.7 s → 6.8 s for the
  monorepo scan, which is what kept `test/audit/class_name_convention_test.dart`
  inside its default timeout under `-j 2`.

**GREEN evidence.**

- `cd zorphy && dart test test/api/api_summary_golden_test.dart`
  → `00:20 +3: All tests passed!`
- `cd zorphy && dart test test/release/` → all passed (release artifacts,
  root changelog, dependency constraints, mutation scope guard).
- `cd zorphy && dart test test/audit/class_name_convention_test.dart`
  → `00:09 +12: All tests passed!`
- `cd zorphy && bash scripts/check_class_names.sh .`
  → `Class and file naming gate passed.`
