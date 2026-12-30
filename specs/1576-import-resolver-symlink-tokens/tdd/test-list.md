---
feature: 1576-import-resolver-symlink-tokens
loop: outside-in
spec_criteria: 2
suite_baseline: green
---
# Test List — 1576: symlink-safe umbrella scan & exact Uint8List match in ImportResolver

Backfilled (issue #392, scope B). The RED/GREEN commands and evidence live in
`tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | the umbrella scan does not follow a symlinked directory out of the umbrella `lib/` (no symlink escape or loop), while real umbrella types are still discovered | #1576 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| R2 | `dart:typed_data` is imported on an exact `Uint8List` type token, never a substring match — a custom `MyUint8ListWrapper` field triggers no import in `resolveImports` or `resolveSubtypeImports`, while real `Uint8List`, `Uint8List?` and `List<Uint8List>` fields still import it | #1576 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | `_dartFiles` lists the umbrella directory with `followLinks: false`, so links surface as `Link` and are skipped | #1576 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| N2 | both `Uint8List` guards use `NamingUtils.extractTypeReferences(f.type).contains('Uint8List')` instead of the substring check | #1576 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart` |
| N3 | the blast-radius callers stay green (external type fields, field helpers, CLI regressions, runtime import resolver, naming utils) | #1576 | unit | DONE | `zorphy/test/cli/services/import_resolver_test.dart`, `zorphy/test/runtime/import_resolver_test.dart` |
