# TDD Test List — 432: copyWith typed params

Feature: type `copyWith` parameters strictly on a generic union variant so an
invalid argument fails at compile time instead of throwing at runtime. The
emitter (`PolymorphicClassEmitter`) now emits a public
`abstract interface class <Class>CopyWith<T>` with strictly-typed `call`
parameters beside a private `final class _<Class>CopyWith<T>` carrier that
widens them to `Object? = _sentinel` via a valid contravariant override.
Companion to `specs/432-copywith-typed-params/tdd/cycle-log.md`; RED→GREEN
evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | Emitted shape carries the public typed `CopyWith` interface, the typed `call`, the `Object?` sentinel carrier, and the `copyWith` getter on the leaf | `zorphy/test/emission/issue_432_copywith_typed_params_test.dart` | DONE |
| 2 | The generated library compiles under `dart analyze --fatal-infos` | `zorphy/test/emission/issue_432_copywith_typed_params_test.dart` | DONE |
| 3 | Runtime: `copyWith()` keeps, `copyWith(staleData: null)` clears, `copyWith(staleData: 99)` replaces — for both `T=int` and `T=int?` | `zorphy/test/emission/issue_432_copywith_typed_params_test.dart` | DONE |
| 4 | Compile-time negative: `orig.copyWith(staleData: 'wrong')` on `AsyncSliceFailed<int>` fails analysis with `argument_type_not_assignable` | `zorphy/test/emission/issue_432_copywith_typed_params_test.dart` | DONE |
| 5 | No-regression: golden, generation, and emission suites stay green | `zorphy/test/golden test/generation test/emission` | DONE |
| 6 | No-regression: patch/lens/JSON-pointer/descriptor call sites and runtime patch suites stay green | `zorphy/test/runtime` | DONE |

## Notes

- The compile-time negative is proven by analyzing a probe call site, not by a
  runtime assertion — the unsound call must be rejected before it runs.
- RED→GREEN commands and outputs are recorded in `tdd/cycle-log.md`.