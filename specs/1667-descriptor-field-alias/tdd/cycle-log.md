# TDD Cycle Log — #1667: descriptor emits the hidden bare `Field`, which a
# zuraffa_core-only parent cannot resolve

Scope: the zorphy descriptor emitter
(`zorphy/lib/src/emission/entity_descriptor_generator.dart` and its
`sections_a.dart` / `sections_b.dart` parts) plus the transparent alias in
`zorphy_annotation/lib/src/query/field.dart`.

## The bug

A generated `.zorphy.dart` part is directive-free: it can only name symbols its
owning library imports. zorro 3.11.8 emitted the legacy `Field<T, V>` name bare
into the part. zuraffa_core 8.0.0-dev.72 re-exports zorphy_annotation with
`hide Field` (issue #2618, to avoid a `code_builder.Field` collision), so a
library whose parent imports only `package:zuraffa_core/zuraffa_core.dart` had
no `Field` in scope and the part failed to compile:

```
error - ...session_refresh_source.zorphy.dart:545:8 - The name 'Field' isn't a type, so it can't be used as a type argument.
error - ...: Undefined class 'Field'.
```

Qualifying to `zorphy_annotation.Field` does NOT fix it (the parent never
imports zorro_annotation, so the prefix is undefined — verified). The fix emits
the transparent alias `ZorphyDescriptorField<T, V>` (a `typedef` for `Field`,
same type, but a name the `hide` does not touch), which resolves through
zuraffa_core's re-export.

**RED evidence** — on the unfixed emitter, the committed regression fails:

Committed regression: `zorphy/test/emission/entity_descriptor_generator_test.dart`
— "descriptor field name survives a hide-Field barrel (#1667) emits
ZorphyDescriptorField, never the bare hidden Field". On the unfixed emitter it
fails (the emitter still spells bare `Field`):

```
$ dart test -j 2 test/emission/entity_descriptor_generator_test.dart
00:02 +10 -1: Some tests failed.

Failing tests:
  test/emission/entity_descriptor_generator_test.dart: descriptor field name survives a hide-Field barrel (#1667) emits ZorphyDescriptorField, never the bare hidden Field
  Which: does not contain 'ZorphyDescriptorField<'
  ... emitted source contains: `static Field<Product, Object?>? _descriptorByPointer(String pointer)`
```

Compile-level RED — the pre-fix generated form (bare `Field`) under the
hide-Field barrel does not analyze (the issue's exact errors, not a weakened
test):

$ dart analyze lib/ → 5 issues found (4 × "The name 'Field' isn't a type" /
  "Undefined class 'Field'" — the reported #1667 error — plus 1 toy warning)
error - parent.tst.dart:4:21 - The name 'Field' isn't a type, so it can't be
  used as a type argument. ... non_type_as_type_argument
error - parent.tst.dart:5:5 - The method 'Field' isn't defined for the type
  '_FooDescriptor'. ... undefined_method
error - parent.tst.dart:8:15 - The name 'Field' isn't a type, so it can't be
  used as a type argument. ... non_type_as_type_argument

After the fix the same construct with the alias analyzes clean ("No issues
found!"), and the real fixed-emitter output compiles clean under the barrel.

## GREEN evidence

After the fix (emitter emits `ZorphyDescriptorField`, alias added to
zorphy_annotation), the same test passes, and the broader descriptor slice is
green — real build_runner output compiled under AOT and round-tripping:

```
$ dart test -j 2 test/emission/composite_principal_key_test.dart \
    test/emission/entity_descriptor_generator/sections_a_test.dart \
    test/emission/entity_descriptor_generator/sections_b_test.dart \
    test/emission/entity_descriptor_generator_test.dart
00:20 +38: All tests passed!

$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart \
    test/runtime/entity_descriptor_evaluated_test.dart
00:07 +29: All tests passed!

$ dart test test/emission/entity_descriptor_test.dart   # real build_runner output, AOT
  ... a generic algorithm over ZorphyEntityDescriptor<T> round-trips under AOT
  All tests passed!
```

`dart analyze --fatal-warnings` clean on both `zorro/lib` and
`zorphy_annotation/lib` (the one `info` in `hierarchy_resolver.dart:344` is
pre-existing and untouched by this change).