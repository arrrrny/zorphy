# Chore Implementation: Preserve a non-`$` declared interface on the generated class

- **Slug**: preserve-declared-interfaces
- **Implemented**: 2026-12-13
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

`PolymorphicClassEmitter._classSpec` now re-declares the spec's plain
(non-`$`) interfaces on the generated concrete class, mirroring the intent
emitter's #864 behavior. A `@ZorphyValue` that implements `Exception` in the
spec is now an `Exception` at runtime, and a leaf does not repeat a clause its
sealed root already declares.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `zorphy/lib/src/emission/polymorphic_class_emitter.dart` | modified | `_classSpec` adds `node.declaredInterfaces` (ancestor-deduped) to `implements` |
| `zorphy/test/emission/polymorphic_class_emitter_test.dart` | modified | paired test: source assertion, runtime `on Exception` probe, leaf dedupe |
| `specs/1050-declared-interface-preservation/tdd/test-list.md` | added | test list |
| `specs/1050-declared-interface-preservation/tdd/cycle-log.md` | added | RED/GREEN evidence |
| `.specify/chores/preserve-declared-interfaces/assessment.md` | added | scoping record |
| `.specify/chores/preserve-declared-interfaces/implement.md` | added | this report |

## Verification

- `cd zorphy && dart test test/emission/polymorphic_class_emitter_test.dart
  test/parser/declared_interfaces_survivors_test.dart
  test/parser/hierarchy_resolver_interfaces_test.dart` → 27 passed.
- `dart analyze --fatal-infos` on the touched files → No issues found.

## Deviations from Assessment

None.
