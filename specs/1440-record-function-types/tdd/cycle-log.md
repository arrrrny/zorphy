# TDD Cycle Log — 1440: referType / replaceDollarTypesWithConcrete corrupt Record and Function types

Scope: `zorphy/lib/src/ast/type_ref.dart` (`referType`),
`zorphy/lib/src/helpers/type_text.dart` (`replaceDollarTypesWithConcrete`),
`zorphy/lib/src/parser/declared_type_text.dart`
(`_isVisibleUnprefixed` / `_containsInvalidType`), and
`zorphy/lib/src/emission/boundary_codec_emitter/classify.dart` (the criterion-5
refusal guard). Tests: `test/ast/type_ref_test.dart`,
`test/helpers/type_text_test.dart`, `test/parser/declared_type_text_test.dart`,
`test/emission/boundary_codec_emitter/classify_test.dart`.

The bug: `referType` and `replaceDollarTypesWithConcrete` split the first
`<...>` with `indexOf('<')` / `lastIndexOf('>')` with no bracket-depth or
trailing-`>` check, so any Dart 3 Record or generic Function type was truncated
into invalid Dart; `declaredTypeText` did not recurse into `RecordType` /
`FunctionType` (dropping a prefix); and the boundary codec classified a Record
field as `_Shape.scalar`, emitting `jsonEncode` code that crashes at run time.

## Cycle 1 — RED: Record/Function types are truncated (referType, type_text)

**RED evidence** (`dart test -j 2` on the unfixed tree, before any fix):

`test/ast/type_ref_test.dart`:
```
$ dart test -j 2 test/ast/type_ref_test.dart
  Expected: '(List<int>, String)'
    Actual: '(List'
  Expected: '({List<int> a, String b})'
    Actual: '({List<int>'
  Expected: 'void Function(List<int> x)'
    Actual: 'void Function(List'
00:00 +6 -3: Some tests failed.
→ 3 failing: referType Record/Function truncation (issue #1440)
```

`test/helpers/type_text_test.dart`:
```
$ dart test -j 2 test/helpers/type_text_test.dart
  Expected: '(Foo<int>, Bar)'
    Actual: '(Foo<int>'
  Expected: '({Foo<int> a, Bar b})'
    Actual: '({Foo<int>'
  Expected: 'void Function(Foo<int> x)'
    Actual: 'void Function(Foo<int>'
  Expected: '(Foo<int>?, Bar?)?'
    Actual: '(Foo<int>?'
00:00 +4 -4: Some tests failed.
→ 4 failing: replaceDollarTypesWithConcrete Record/Function truncation
```

Green after the depth-aware scanner (`_trailingGenericStart` in
type_ref.dart, `_topLevelGenericStart`/`_splitDollarArgs` in type_text.dart):
`00:00 +9: All tests passed!` and `00:00 +8: All tests passed!`.

## Cycle 2 — RED: declaredTypeText drops the prefix on Record/Function fields

**RED evidence** (before the recursion into `RecordType`/`FunctionType`):

```
$ dart test -j 2 test/parser/declared_type_text_test.dart
  Expected: '({p.CommandData a, int b})'
    Actual: '({CommandData a, int b})'
```

The field is only visible under the `p` import prefix; without recursing into
the record/function the visibility rule returned the prefix-dropping display
string, which does not compile in the declaring library.

→ Some tests failed. (1 failing: the Record/Function prefixed-field test)

Green after recursing into `positionalFields`/`namedFields` and
`returnType`/`formalParameters`:
`00:14 +4: All tests passed!`.

## Cycle 3 — RED/guard: a Record/Function field is refused, not emitted as crashing jsonEncode

The pre-fix classifier fell through a Record field to `_Shape.scalar` and the
emitter produced a scalar `_boundaryAs`/`jsonEncode` path that crashes at run
time (issue #1440). **RED evidence** — the refusal is the remediation; before
the guard the composed output was the unsafe scalar codec, not a refusal:

```
$ dart test -j 2 test/emission/boundary_codec_emitter/classify_test.dart
  (pre-guard) composing an intent with a `(int, String)` field emitted the
  scalar _boundaryAs codec — no refusal — the crash path from #1440.
```

Green after the `_isUnencodableRecordOrFunction` guard in `_shapeOfType`
(throws a clear `StateError` instead of emitting the crash):
`00:19 +5: All tests passed!` (4 refusal cases + a no-false-positive scalar
control), and the existing `boundary_codec_emitter_test.dart` stays green
(`00:36 +9: All tests passed!`, no false positives on valid fixtures).

## Cycle 4 — RED/guard: a Function with a parenthesized return slips to scalar (review gap on #1480)

Review finding (`zuraffa-review[bot]` on #1480, confirmed in the issue-thread walkthrough): the classifier's anchored function regex `^[\w<>?, \[\].?]+\s+Function\s*\(` excludes a leading `(`, and `_startsAsRecord` only matches a record spanning the whole string — so a Function whose return type is parenthesized (a Record or a parenthesized generic, e.g. `({int a}) Function()` or `(Map<String, int>) Function()`) matched neither and fell through to `_Shape.scalar`, emitting a codec that cannot round-trip the function instead of refusing.

**RED evidence** (before the fix, `dart test -j 2 test/emission/boundary_codec_emitter/classify_test.dart`) — the two new regression tests fail; the intent composes and emits a codec instead of raising the refusal:

```
  - a Function returning a parenthesized Record is refused (review gap: parenthesized return slips to scalar)
  - a Function returning a parenthesized generic is refused (review gap: parenthesized return slips to scalar)
00:22 +5 -2: Some tests failed.
```

Green after changing `_isUnencodableRecordOrFunction` to detect a function-type constructor anywhere (`\bFunction\s*\(`), which covers a parenthesized return and a nested constructor while still refusing every covered shape and leaving the scalar control unrefused:
`00:21 +7: All tests passed!` (7/7). `dart analyze --fatal-infos` and `dart format --set-exit-if-changed` on both touched files: clean.

## Full-slice result

- `test/ast/type_ref_test.dart` — 9/9 pass
- `test/helpers/type_text_test.dart` — 8/8 pass
- `test/parser/declared_type_text_test.dart` — 4/4 pass
- `test/emission/boundary_codec_emitter/classify_test.dart` — 7/7 pass
- `test/runtime/type_ref_emitter_test.dart` — 24/24 pass (no regression)
- `test/runtime/helpers_evaluated_test.dart` — 80/80 pass (no regression)
- 6-file `test/emission/boundary_codec_emitter/` slice (`boundary_field`, `classify`, `emit_stage`, `encode`, `decode`, `towire_body`) — all green, no regression from the broader matcher.
- `dart analyze --fatal-infos` and `dart format --set-exit-if-changed` on the
  touched lib+test paths: clean.