# Issue #1506 / PR #1524 — review-fix cycle log

Feature: apply the PR #1524 review findings on `fix/issue-1506` — field-formal
annotation union across constructors, formal-parameter enum fallback
validation, generic redirect comparator guards (`Object`/`Null`/`_splitGeneric`
and full type text in `_ParamShape`), archetype-scoped `$` rewriting in
computed getters, re-export prefix resolution, and strengthened fixtures (legal
redirecting factories, competing constructor defaults, barrel re-export).

Every command was run from the `/tmp` task clone of `arrrrny/zorphy` on
`fix/issue-1506`, in the `zorphy/` package directory.

---

## Cycle 1 — review-finding regressions fail on the pre-fix head

The new and updated tests were written first and run against head `a0ad7476`
before any library change. Thirteen cases failed across the four touched test
files: the computed getter lowered a local `$value`, the legal factory redirect
to `List<num>` was not emitted, the earlier unannotated constructor erased
field-formal `@ZorphyRedacted`/`@JsonKey`/`@ZorphyDomainBool`, a mismatched
formal `unknownEnumValue` produced no E012, named-constructor defaults leaked
into `fromTrusted` ahead of the unnamed constructor's, a barrel-re-exported
enum prefix was dropped (`unknownValue: Tier.unknown` beside `e.Tier`),
`Object`/`Null` were treated as unconditional top targets, invalid
`List<String> -> List<int>` and trailing-function generic types were accepted.

**RED evidence (commands run):**

```
$ cd zorphy && dart test -j 2 test/emission/issue_1506_test.dart test/emission/polymorphic_class_emitter/class_spec_stage_test.dart test/emission/polymorphic_class_emitter/class_named_constructors_test.dart test/parser/hierarchy_resolver/node_reader_fields_test.dart
00:00 +4 -1: test/emission/polymorphic_class_emitter/class_spec_stage_test.dart: class assembly computed getter bodies lower archetype references and keep unrelated $ bindings intact [E]
  Expected: contains 'final $value = 1;'
    Actual: 'final class Route ... String get label {\n    final value = 1;\n    return \'v=${$value}\';\n  }'
00:01 +20 -2: test/emission/polymorphic_class_emitter/class_named_constructors_test.dart: a nullable source is not assignable to non-nullable Object [E]
00:01 +20 -3: test/emission/polymorphic_class_emitter/class_named_constructors_test.dart: Null is not an unconditional top target [E]
00:01 +22 -4: test/emission/polymorphic_class_emitter/class_named_constructors_test.dart: incompatible generic arguments are rejected: List<String> -> List<int> [E]
00:01 +22 -5: test/emission/polymorphic_class_emitter/class_named_constructors_test.dart: a trailing function suffix after the generic is rejected [E]
00:07 +23 -6: test/emission/issue_1506_test.dart: #1506 item 1 — _rewriteVariants on computed getter bodies an unrelated local $ binding and its interpolated reference are preserved verbatim [E]
00:09 +27 -7: test/parser/hierarchy_resolver/node_reader_fields_test.dart: field-formal annotations across constructors (#1524 review) $AnnotatedFirst keeps redaction when an unannotated constructor also exists [E]
00:09 +27 -8: test/parser/hierarchy_resolver/node_reader_fields_test.dart: field-formal annotations across constructors (#1524 review) $AnnotatedFirst keeps @JsonKey wire name and @ZorphyDomainBool union-wise [E]
00:09 +29 -9: test/emission/issue_1506_test.dart: #1506 item 3 — _ParamShape.of generic comparison a VALID generic factory redirect List<int> -> List<num> is carried to IR and emitted [E]
  Expected: contains 'NumBox.int('
    Actual: 'final class NumBox implements ZorphyValueBase, ZorphyBoundedWireEncodable {'
00:10 +30 -10: test/parser/hierarchy_resolver/node_reader_fields_test.dart: field-formal enum fallback validation (#1524 review) an incompatible formal-parameter unknownEnumValue is diagnosed [E]
  Expected: contains ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch
00:11 +30 -11: test/emission/issue_1506_test.dart: #1506 item 4 — field-formal annotations on field-formal parameters field-formal annotations survive an unannotated constructor in either declaration order [E]
00:12 +31 -12: test/emission/issue_1506_test.dart: #1506 item 5 — constructor default priority (unnamed-first), pinned the unnamed const constructor carries the spec defaults and fromTrusted mirrors them (no drift) [E]
  Actual: 'NetCfg.fromTrusted({this.host=\'competing\',this.port=1,this.timeout=constDuration(seconds:1)});'
00:13 +34 -13: test/emission/issue_1506_test.dart: #1506 item 6 — unknownEnumValue re-export prefix: pinned decode a prefixed-import unknownEnumValue decodes through the prefixed constant (via a barrel re-export) [E]
  Actual: 'unknownValue: Tier.unknown,' (beside `enumByName<e.Tier>`)
00:15 +44 -13: Some tests failed.
dart test -j 2 test/emission/issue_1506_test.dart test/emission/polymorphic_class_emitter/class_spec_stage_test.dart test/emission/polymorphic_class_emitter/class_named_constructors_test.dart test/parser/hierarchy_resolver/node_reader_fields_test.dart → 00:15 +44 -13: Some tests failed.
```

## Cycle 2 — fixes make the slice green

**GREEN:**

```
$ cd zorphy && dart test -j 2 test/emission/issue_1506_test.dart test/emission/polymorphic_class_emitter/class_spec_stage_test.dart test/emission/polymorphic_class_emitter/class_named_constructors_test.dart test/parser/hierarchy_resolver/node_reader_fields_test.dart
00:16 +57: All tests passed!
```

`dart analyze` on the nine touched lib/test files reports no issues, and
`dart format --set-exit-if-changed` is clean.
