# TDD Cycle Log — Issue #432

## Cycle 1 — RED: the unsound `copyWith` on a nullable generic field

**RED evidence.** Reproduced the issue's exact shape through the real emitter
(`PolymorphicClassEmitter.emit` on a `$AsyncSliceFailed<T>` union variant with
`String failure` + `T? staleData`) and compiled a caller against it:

- Old emitted method:
  `AsyncSliceFailed<T> copyWith({String? failure, Object? staleData = _sentinel})`
  with body `staleData: identical(staleData, _sentinel) ? this.staleData : staleData as T?`.
- `dart analyze --fatal-infos` on the call site
  `orig.copyWith(staleData: 'wrong')` (with `orig` an `AsyncSliceFailed<int>`)
  → **`No issues found!`** — the invalid call compiles.
- `dart run` of the same call → **`TypeError: type 'String' is not a subtype
  of type 'int?'`** at runtime (the `as T?` cast throws).

Failing command + output (pre-fix emitter, faithful repro of the issue's
`AsyncSliceFailed<int>` example):

```
$ dart analyze probe.dart
Analyzing probe.dart...
No issues found!
$ dart run probe.dart
Unhandled exception: TypeError: type 'String' is not a subtype of type 'int?'
```

## Cycle 2 — GREEN: public typed interface + private sentinel carrier

Fix in `zorphy/lib/src/emission/polymorphic_class_emitter.dart`: `_copyWith`
 became `_copyWithGetter`, and each concrete leaf now emits beside itself
`copyWithCarrierSpecs` — a public `abstract interface class
<Class>CopyWith<T>` whose `call` types every parameter strictly
(`T? staleData`), plus a private `final class _<Class>CopyWith<T>` whose
`call` widens them to `Object? = _sentinel` via a valid contravariant
override (`T? <: Object?` for every `T`).

**GREEN evidence** (all run in `zorphy/`):

- `dart test test/emission/issue_432_copywith_typed_params_test.dart`
  → `00:15 +4: All tests passed!`
  - emitted shape: `abstract interface class AsyncSliceFailedCopyWith<T>`,
    `T? staleData` in the interface's `call`, `Object? staleData = _sentinel`
    on the carrier, `AsyncSliceFailedCopyWith<T> get copyWith` on the leaf;
  - the generated library compiles under `dart analyze --fatal-infos`;
  - runtime: `copyWith()` keeps `1`, `copyWith(staleData: null)` clears to
    `null`, `copyWith(staleData: 99)` replaces with `99` — for both `T=int`
    and `T=int?`;
  - compile-time negative: `orig.copyWith(staleData: 'wrong')` on
    `AsyncSliceFailed<int>` fails analysis with `argument_type_not_assignable`.
- `dart test test/golden test/generation test/emission` → All tests passed.
- `dart test test/runtime test/release test/archetypes` → All tests passed.
- `dart analyze --fatal-infos lib test/golden test/generation
  test/emission/issue_432_copywith_typed_params_test.dart` → No issues found!
- `dart format --set-exit-if-changed` clean on all touched files.

## Cycle 3 — no-regression sweep

- Patch/lens/JSON-pointer/descriptor emitters call `target.copyWith(...)`;
  a getter returning a callable keeps those call sites compiling — proven by
  the green `test/golden/polymorphic_patch_golden_test.dart` and
  `test/runtime` patch suites above.
- Text pins updated in `entity_and_value_golden_test.dart`,
  `issue_223_v3_archetypes_e2e_test.dart`, `issue_231_v3_matchers_morphing_test.dart`,
  `issue_278_cross_library_base_merge_test.dart`, `nullable_type_param_lint_test.dart`.

## Cycle 4 — review findings on #436 (follow-up PR #437)

Four review findings on the merged #436, fixed in `fix/review-findings-436`.

**RED evidence (commands run):** reverted the two lib files to `origin/master`
and ran the new regression tests against the unfixed emitter:

```
$ dart test test/emission/issue_432_copywith_typed_params_test.dart \
    test/generation/issue_278_cross_library_base_merge_test.dart -j 1
00:13 +4 -1: issue #432 — typed copyWith parameters a model named
  <Other>CopyWith is refused at generation (#436) [E]
  Expected: throws <Instance of 'ArgumentError'> with `message`: contains 'TaskCopyWith'
    Actual: <Closure: () => String>
→ 00:14 +13 -1: Some tests failed.
```

And the cross-library override, regenerated with the unfixed lib and analyzed
as a library graph (the example's own `analysis_options` excludes
`*.zorphy.dart`, so the override is only visible here):

```
$ dart analyze lib   # /tmp copy of the generated crosslib parts, unfixed lib
  error - circle.zorphy.dart:15:22 - 'Circle.copyWith' ('CircleCopyWith Function()')
    isn't a valid override of 'Intermediate.copyWith' ('IntermediateCopyWith Function()'). - invalid_override
  error - intermediate.zorphy.dart:13:28 - 'Intermediate.copyWith'
    ('IntermediateCopyWith Function()') isn't a valid override of 'Shape.copyWith'
    ('ShapeCopyWith Function()'). - invalid_override
```

### GREEN

- `polymorphic_class_emitter.dart`: cross-library child `CopyWith` interface now
  `implements` its superclass's `CopyWith` (return-type covariance) — the
  `invalid_override` is gone; `emitNode` (self-contained, no `extends`) keeps a
  standalone interface via `includeSuperInterface: false`. The carrier's
  misnamed `// ignore: unused_local_variable` is dropped (`_value` is a field;
  the bare `_value;` read already suppresses `unused_field`). The `emit` walk
  computes a leaf's inherited-field union once and passes it to both the class
  spec and the carrier (was built twice).
- `archetype_composer.dart`: a model named `<Other>CopyWith` that would collide
  with a leaf's generated interface is refused at generation via
  `ArgumentError` (fail-closed, matching the pruned-field convention) instead of
  emitting a `duplicate_definition`.
- GREEN: `dart test test/emission/issue_432_copywith_typed_params_test.dart
  test/generation/issue_278_cross_library_base_merge_test.dart` → All tests
  passed (incl. the new collision + cross-library override/analysis tests);
  `test/golden/entity_and_value_golden_test.dart` (emitNode self-containment),
  `nullable_type_param_lint`, `issue_223`, `issue_231` → All tests passed.
  `dart analyze` clean on both lib files; `dart format --set-exit-if-changed`
  clean on all touched files.
