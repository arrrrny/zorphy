# Cycle log — arrrrny/zorphy#1232

## Cycle 1 — the part is formatted at the consumer's language version

**RED evidence:**

- `cd zorphy && dart test -j 2 test/emission/shared_part_builder_format_test.dart`
  → `00:08 +1 -1: Some tests failed.`
  - `a 3.11 package writes a 3.11 fixed point`: the emitted part was not a
    fixed point of `DartFormatter(languageVersion: 3.11.0)` — the 3.11
    formatter re-wraps the over-long
    `expected: 'String (one of: zfa_column_node, …)'` literal that the builder
    left on one line.

**Diagnosis.** No exception is caught for this input: `_format` returned a
SUCCESSFUL format, but at the latest style. `PackageConfig.packageOf` resolves
filesystem uris against each package's root directory; a build asset's
`AssetId.uri` is `package:<pkg>/<path>` (or `asset:` outside `lib/`), so the
lookup always answered null and the formatter fell back to
`DartFormatter.latestLanguageVersion`. At language version >= 3.13 dart_style
enables `useSoftOverflow`, which leaves the long literal unwrapped; a consumer
at language version 3.11 (its pubspec's `environment: sdk:` lower bound)
re-wraps it, so `dart format --output=none --set-exit-if-changed` exits 1.

**GREEN step.** `zorphy/lib/src/shared_part_builder.dart`: `languageVersionOf`
looks the owning package up by name from the asset id
(`packageConfig[inputId.package]`) instead of `packageOf(inputId.uri)`, so the
formatter runs with the same language version the consumer's CLI resolves.

**GREEN evidence:**

- `cd zorphy && dart test -j 2 test/emission/shared_part_builder_format_test.dart test/shared_part_builder_test.dart`
  → `00:18 +11: All tests passed!`
- `dart analyze lib/src/shared_part_builder.dart test/shared_part_builder_test.dart test/emission/shared_part_builder_format_test.dart test/support/shared_part_builder_harness.dart`
  → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the same four files
  → exit 0.
