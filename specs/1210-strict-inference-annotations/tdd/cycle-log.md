# Issue #1210 — TDD cycle log

Feature: annotation-form `@ZorphyField(…)` / `@ZorphyIndex(…)` must not trip
`inference_failure_on_instance_creation` under `strict-inference`.

Each cycle is RED first (the command and its failure recorded) then GREEN (the
same command after the smallest change that satisfies it). Commands run from
`zorphy_annotation/` unless stated otherwise.

---

## Cycle 1 — a bare annotation falls back to `dynamic`

The paired tests (`test/zorphy_field_test.dart`,
`test/zorphy_index_test.dart`) use the bare annotation forms a consumer writes
and assert the inferred type argument is the declared bound. The class had no
bound, so the fallback was `dynamic`.

**RED evidence (commands run):**

```
$ dart test -j 2 test/zorphy_index_test.dart test/zorphy_field_test.dart
Expected: Type:<ZorphyIndex<Object?>>
  Actual: Type:<ZorphyIndex<dynamic>>
test/zorphy_index_test.dart 29:7  main.<fn>.<fn>
Expected: Type:<ZorphyField<Object?, Object?>>
  Actual: Type:<ZorphyField<dynamic, dynamic>>
test/zorphy_field_test.dart 1127:7  main.<fn>.<fn>
  → 00:00 +59 -2: Some tests failed.

Failing tests:
  test/zorphy_field_test.dart: ZorphyField annotation wire metadata (#1025) a bare annotation instantiates both parameters from bounds
  test/zorphy_index_test.dart: ZorphyIndex annotation form a bare annotation instantiates T from its bound, not dynamic
```

**GREEN step.** `ZorphyField<T extends Object?, V extends Object?>` and
`ZorphyIndex<T extends Object?>` in `lib/src/zorphy_field.dart`; the bound is
the implicit one made explicit, so the type set and every runtime use are
unchanged.

**GREEN evidence.**

```
$ dart test -j 2 test/zorphy_index_test.dart test/zorphy_field_test.dart
00:00 +61: All tests passed!

$ dart analyze
1 issue found (pre-existing info in lib/src/list_patch_delta.dart, untouched)

$ tool/api_summary_regenerate.sh --check
(no output; golden matches after `tool/api_summary_regenerate.sh`)
```
