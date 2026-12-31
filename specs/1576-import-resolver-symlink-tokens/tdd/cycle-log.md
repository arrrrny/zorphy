# TDD Cycle Log — 1576: symlink-safe umbrella scan & exact Uint8List match in ImportResolver

Scope: `zorphy/lib/src/cli/services/import_resolver.dart` (`_dartFiles`, the
`Uint8List` guard in `resolveImports` / `resolveSubtypeImports`),
`zorphy/test/cli/services/import_resolver_test.dart` (the paired test), and
this log.

Defect (issue #1576): the umbrella scan called `listSync()` with the default
`followLinks: true`, so a symlinked directory inside an umbrella `lib/` was
descended into (symlink loop / escape risk), and the `dart:typed_data` import
fired on any field type whose *string* contained `Uint8List` — a custom
`MyUint8ListWrapper` triggered a false import in both `resolveImports` and
`resolveSubtypeImports`.

## Cycle 1 — RED: both defects reproduce on the unfixed tree

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart` → `00:00 +16 -3: Some tests failed.`

  Three failures, for the issue's exact reasons (the three controls passed):

  ```
  Expected: not contains 'EscapedType'
    Actual: Set:['ZfaMoney', 'EscapedType']
    the umbrella scan must not follow symlinks out of the umbrella lib (issue #1576)

  Expected: not contains 'import \'dart:typed_data\';'
    Actual: Set:['import \'../enums/index.dart\';', 'import \'dart:typed_data\';']
    MyUint8ListWrapper is not the dart:typed_data type (#1576).

  Expected: not contains 'import \'dart:typed_data\';'
    Actual: Set:['import \'../enums/index.dart\';', 'import \'dart:typed_data\';']
    same exact-token rule in subtype resolution (#1576).
  ```

  The three controls (real `Uint8List`, nullable `Uint8List?`,
  `List<Uint8List>`) passed on the unfixed tree — they pin that the fix must
  not over-reach.

## Cycle 2 — GREEN: the fix lands, every red test passes

- `cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart` →
  `00:00 +19: All tests passed!`
- Blast-radius slice (`-j 2`, two chunks by area):
  - `dart test -j 2 test/cli/services/import_resolver_test.dart test/cli/services/external_type_field_test.dart test/cli/entity_creator/field_helpers_test.dart test/cli/issue_1455_regression_test.dart` → `00:27 +58: All tests passed!`
  - `dart test -j 2 test/runtime/import_resolver_test.dart test/utils/naming_utils_test.dart` → `00:00 +49: All tests passed!`
- `dart analyze lib/src/cli/services/import_resolver.dart test/cli/services/import_resolver_test.dart` → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on both touched paths → clean.

The fix (smallest diff, `zorphy/lib/src/cli/services/import_resolver.dart`):
`_dartFiles` now passes `followLinks: false` — symlinks surface as `Link` and
are skipped by the existing `is File` / `is Directory` walk — and both
`Uint8List` guards match the exact token via
`NamingUtils.extractTypeReferences(f.type).contains('Uint8List')` instead of
the substring `f.type.contains('Uint8List')`.