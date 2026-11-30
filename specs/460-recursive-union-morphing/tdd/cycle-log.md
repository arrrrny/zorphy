# TDD Cycle Log — 460: recursive @ZorphyUnion variant fields emit non-compiling changeTo* morphing methods

Scope: `zorphy/lib/src/emission/polymorphic_morphing_emitter.dart`.

A `@ZorphyUnion` with a recursive (self-referential) variant field generated
non-compiling `changeTo*` morphing methods: `_parameter()` built each parameter
type from `field.emittedType` verbatim, keeping the abstract source spelling
(`$$Root` / `$Variant`) while the `fromTrusted` constructor the body forwards to
requires the concrete generated type.

## Cycle 1 — RED: new test against the unfixed emitter

The new `recursive union (#460)` test and the `every composed fixture analyzes
clean` test were run against the base (unfixed) emitter. Both fail with the
generated `changeTo*` parameters keeping the abstract `$`/`$$` spelling.

**RED evidence (commands run, outputs excerpted):**

```bash
dart test -j 2 test/generation/issue_231_v3_matchers_morphing_test.dart
```

  → `00:13 +8 -2: Some tests failed` against the base (unfixed) emitter; excerpt:

```text
00:13 +8 -2: Some tests failed.

Failing tests:
  test/generation/issue_231_v3_matchers_morphing_test.dart: issue #231 — v3 union matchers, morphing and generic hierarchies every composed fixture analyzes clean
  test/generation/issue_231_v3_matchers_morphing_test.dart: issue #231 — v3 union matchers, morphing and generic hierarchies recursive union (#460): changeTo* morphing parameters lower the abstract root/variant spelling to the concrete generated type

  Expected: empty
    Actual: [
      'nodes.zorphy.dart:37586: argument_type_not_assignable — The argument type \'List<$SelectOptionNode>\' can\'t be assigned to the parameter type \'List<SelectOptionNode>\'. ',
      'nodes.zorphy.dart:38143: argument_type_not_assignable — The argument type \'List<$$ShadNode>\' can\'t be assigned to the parameter type \'List<ShadNode>\'. ',
      'nodes.zorphy.dart:38166: argument_type_not_assignable — The argument type \'$$ShadNode?\' can\'t be assigned to the parameter type \'ShadNode?\'. ',
      'nodes.zorphy.dart:38714: argument_type_not_assignable — The argument type \'List<$$ShadNode>\' can\'t be assigned to the parameter type \'List<ShadNode>\'. ',
      'nodes.zorphy.dart:38737: argument_type_not_assignable — The argument type \'$$ShadNode?\' can\'t be assigned to the parameter type \'ShadNode?\'. ',
      'nodes.zorphy.dart:38954: argument_type_not_assignable — The argument type \'List<$SelectOptionNode>\' can\'t be assigned to the parameter type \'List<SelectOptionNode>\'. '
    ]
```

## Cycle 2 — GREEN: lower the parameter type with `_lowerType`

`_parameter()` now lowers the field's emitted type with the same `$`-stripping
`_lowerType` the class emitter applies to every other surface, so a recursive
`List<$$ShadNode>` emits as `List<ShadNode>` and a sibling-variant
`List<$SelectOptionNode>` as `List<SelectOptionNode>`.

**GREEN evidence (commands run):**

```bash
dart test -j 2 test/generation/issue_231_v3_matchers_morphing_test.dart
dart analyze lib/src/emission/polymorphic_morphing_emitter.dart test/generation/issue_231_v3_matchers_morphing_test.dart
```

```text
00:10 +10: All tests passed!
```

```text
No issues found!
```