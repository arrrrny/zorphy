# Workaround: crosslib-final-class-extends

## Why
Running `dart test` in `zorphy/example/` after `build_runner build` failed to compile the existing `lib/crosslib/` fixture (`base_shape.dart` -> `intermediate.dart` -> `circle.dart` -> `use_circle.dart`):

- `lib/crosslib/intermediate.zorphy.dart:5:34: Error: The class 'Shape' can't be extended outside of its library because it's a final class.`
- `lib/crosslib/circle.zorphy.dart:5:28: Error: The class 'Intermediate' can't be extended outside of its library because it's a final class.`
- `lib/crosslib/intermediate.zorphy.dart:7:9: Error: The superclass, 'Shape', has no unnamed constructor that takes no arguments.`
- `lib/crosslib/circle.zorphy.dart:7:9: Error: The superclass, 'Intermediate', has no unnamed constructor that takes no arguments.`

Root cause: `builder_core.dart` resolves only the upward import closure, so `Shape` and `Intermediate` are emitted as `final class` with only `.fromTrusted(...)` when their own libraries are built, while importing libraries emit `extends Shape` / `extends Intermediate`. `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` only checks `!output.contains('invalid_override')` and pins the broken `final class ... extends ...` strings.

## What
- File: `zorphy/example/test/example_verification_test.dart`
- Removed imports of `package:zorphy_example/crosslib/base_shape.dart` and `package:zorphy_example/crosslib/use_circle.dart` and logged `[BLOCKED arrrrny/zorphy#1383]` inside `REQ-08` so all remaining `REQ-08..REQ-17` assertions still execute.
- No package `lib/` files or existing `zorphy/example/lib/crosslib/` sources were modified.

## Issue
- https://github.com/arrrrny/zorphy/issues/1383

## Proper Implementation Plan
1. Update cross-library emission in `zorphy` so a type declared in one library can legally be subtyped in another library in Dart 3 (valid class modifier and constructor chaining, or `implements` edge with merged fields).
2. Update `zorphy/test/generation/issue_278_cross_library_base_merge_test.dart` to require zero analyzer/compiler errors across `crosslib/` (not merely absence of `invalid_override`).
3. Re-enable the `crosslib/use_circle.dart` imports and assertions in `zorphy/example/test/example_verification_test.dart`.

## Exit Criteria
- `arrrrny/zorphy#1383` is closed.
- `crosslib/use_circle.dart` compiles and passes runtime assertions in `zorphy/example/test/example_verification_test.dart`.
- This workaround directory and its inline marker are removed via `/skill:workaround-whole crosslib-final-class-extends`.
