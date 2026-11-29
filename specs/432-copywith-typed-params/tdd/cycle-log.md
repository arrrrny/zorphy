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
