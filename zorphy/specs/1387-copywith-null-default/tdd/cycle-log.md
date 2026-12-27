# Cycle Log — 1387: CopyWith interface implied a null default, firing avoid_redundant_argument_values on null-clearing calls

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-27. Issue: arrrrny/zorphy#1387.

---

## Cycle 1 — the public CopyWith interface implied a `null` default for concrete nullable fields

**Test-first step.** Wrote `zorphy/test/emission/issue_1387_copywith_null_default_test.dart`
BEFORE touching the emitter. It (a) asserts the emitted `<Class>CopyWith`
interface carries `Object? <field> = _sentinel` for a concrete nullable field
(and that a generic `T?` field stays strict, the #432 boundary) and (b) runs a
consumer that calls `copyWith(nickname: null)` through the real generated
carrier, analyzed under `--fatal-infos` with `avoid_redundant_argument_values`
(a very_good_analysis rule) plus a runtime clear/keep/replace check.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy && dart test -j 2 test/emission/issue_1387_copywith_null_default_test.dart`
  → `00:13 +0 -2: Some tests failed.`
  - the analyze probe over the consumer:
    `info - main.dart:7:43 - The value of the argument is redundant because it matches the default value. Try removing the argument. - avoid_redundant_argument_values`
    `info - main.dart:25:41 - ... - avoid_redundant_argument_values`
    (the exact diagnostic from the issue; the two call sites are
    `copyWith(nickname: null)` and the non-nullable-guard call).
  - the shape assertion: the interface block read
    `Widget call({String? id, String? nickname, int? count});` — no sentinel
    default on the interface, so the analyzer saw the implicit `null` default.

**GREEN step.** Implemented (smallest change set):

- `zorphy/lib/src/emission/polymorphic_class_emitter/class_value_members.dart`
  — in `copyWithCarrierSpecs`, the public interface's `call` parameter for a
  sentinel-using CONCRETE nullable/dynamic field now emits `Object? = _sentinel`
  (matching the carrier) instead of the strict nullable type with an implicit
  null default. A generic type-parameter field (`T? staleData`) keeps the strict
  `T?` interface parameter on purpose — widening it would reintroduce the
  runtime-cast hole #432 fixed and break its compile-time negative test. The
  carrier, the three-way runtime semantics, and non-nullable fields are untouched.

**GREEN re-run:**

- `cd zorphy && dart test -j 2 test/emission/issue_1387_copywith_null_default_test.dart`
  → `00:16 +2: All tests passed!` (analyze clean under `avoid_redundant_argument_values`;
  runtime: null clears, omission preserves, value replaces, non-nullable fields keep).
- `dart analyze` on the changed lib + test paths → `No issues found!`
- Regression slice (the #432/#433/#435 file + the direct unit tests for the
  changed emitter + #1236 nullable carrier + composer tests), 19 tests →
  `All tests passed!` — the generic `T?` strictness and the compile-time
  negative (`copyWith(staleData: "wrong")` still an error) both hold.

**Disclosed not run:** the full zorphy suite (the merge gate's job per the
repo's test-run slicing rule; an implement task runs slices and defers the full
suite to `scripts/local_ci.sh`). Slices run here cover the changed emitter's
direct unit tests, the #432/#433/#435 carrier regressions, the #1236 nullable
carrier, and the composer tests.
