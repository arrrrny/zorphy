# TDD Cycle Log — 538: migrate_v3 must keep the mandatory `*.zorphy.dart` part directive

Scope: `zorphy/lib/src/migration/part_directive_cleaner.dart` (logic + docs) and
`zorphy/lib/src/migration/v3_codemod.dart` (docs only).

The v3 shared-part builder (`shared_part_builder.dart`) writes a `part of` file
but never adds the matching `part` directive to the library — the directive is
the consumer's to declare (`project_validator.dart` treats
`part '<library>.zorphy.dart';` as the correct end state). The old
`PartDirectiveCleaner` stripped EVERY `.zorphy.dart` directive on migration
(#249), which broke analysis after migration because the generated part was no
longer referenced. The fix keeps a correctly-named directive, replaces a stale
differently-named one with the correct name, and never strips blind when the
library name is unknown.

## Cycle 1 — RED: the new contract fails against the unfixed cleaner

The new tests in `test/migration/migrate_v3_test.dart` encode the keep-the-part
contract. Run against the base (unfixed) `part_directive_cleaner.dart`
(`git checkout <merge-base> -- zorphy/lib/src/migration/part_directive_cleaner.dart`),
the suite fails: the behavioral cases strip the directive, and the cases that
read the new `restoredZorphyPart` field do not even compile.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/migration/migrate_v3_test.dart
```

  → `00:00 +0 -1: Some tests failed.` against the base (unfixed) cleaner; the
behavioral failure (a probe using only the stable `transform` API) shows the
directive is stripped:

```text
00:00 +0: correctly-named zorphy part survives migration (#538)
00:00 +0 -1: correctly-named zorphy part survives migration (#538) [E]
  Expected: contains 'part \'product.zorphy.dart\';'
    Actual: 'import \'package:zorphy_annotation/zorphy_annotation.dart\';\n'
              '\n'
              '\n'
              '@ZorphyEntity(principalKey: #id)\n'
              'abstract class $Product {\n'
              '  String get id;\n'
              '}\n'
              ''
     Which: does not contain 'part \'product.zorphy.dart\';'

00:00 +0 -1: Some tests failed.
```

The full new test file additionally fails to load against the base cleaner
because the result type has no `restoredZorphyPart` getter yet:

```text
test/migration/migrate_v3_test.dart:521:23: Error: The getter 'restoredZorphyPart' isn't defined for the type 'PartDirectiveCleanResult'.
00:00 +0 -1: Some tests failed.
```

## Cycle 2 — GREEN: keep the correctly-named part, replace a stale one

`PartDirectiveCleaner.clean` now computes the library's own zorphy URI
(`<library>.zorphy.dart`) and, for each `part '*.zorphy.dart';` directive:

- keeps it when the URI matches the library name (the mandatory v3 part, #538);
- removes it and re-inserts the correct name when it points at a stale,
  differently-named file (reporting the stale URI so `--apply` deletes it);
- leaves it untouched when the library name is unknown (never strip blind).

`PartDirectiveCleanResult` gains `restoredZorphyPart` (the re-inserted correct
name, null when a correct directive was kept or none existed), and `changed`
accounts for it. `v3_codemod.dart` only updates its doc comment to match.

**GREEN evidence (command run, output excerpted):**

```bash
dart test -j 2 test/migration/migrate_v3_test.dart
```

```text
00:00 +34: v3 codemod — whole-corpus invariants no v2 preset or generate* toggle survives anywhere
00:00 +35: v3 codemod — whole-corpus invariants a file with no v2 constructs is returned unchanged
00:00 +36: All tests passed!
```