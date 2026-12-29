# zorphy_migrator Example

Self-verifying runnable example covering `REQ-18` from
[`EXAMPLE_PLAN.md`](../../EXAMPLE_PLAN.md) using a local `path: ../` dependency
(and `pubspec_overrides.yaml` for the in-repo `zorphy_annotation` sibling).

## Setup & Run

```bash
cd zorphy_migrator/example
dart pub get
dart format --output=none --set-exit-if-changed .
dart analyze --fatal-infos
dart run
```

The runner builds temporary offline fixtures (including minimal local stubs for
`package:freezed_annotation` and `package:json_annotation` so zero network
access is needed), exercises both the library API and the `zorphy_migrator` CLI
subprocess, prints `[PASS] REQ-18: Freezed & Exchangeable Migrator`, and ends
with `ALL CHECKS PASSED`.

## Feature × Public Surface × Assertion Matrix

| ID | Feature Area | Public Surface Covered | Core Assertions | Status |
| -- | ------------ | ---------------------- | --------------- | ------ |
| REQ-18 | Freezed & Exchangeable Migrator | `MigratorCli`, `ExchangeableDetector`, `FreezedDetector`, `ZorphyRenderer`, `FreezedField`, `UnionVariant`, `ManualItem`, `ModelDialect`, `FreezedClassModel`, `MigrationReport`, `ConvertedClass`, `Rewriter`, `SpanReplacement`, `replacementsFor`, CLI `bin/zorphy_migrator.dart` | Detects `@freezed` (entity, sealed union, custom-method manual item), `@ExchangeableObject`, and `@ExchangeableEnum`; renders zero-preset v3 archetypes with `@Default` → `@JsonKey(defaultValue: ...)` and preserved `@JsonKey`; verifies `Rewriter`, `MigrationReport.toMarkdown()`, and CLI `--dry-run`, `--fail-on-manual` (exit `1`), and `--apply --report MIGRATION.md` | PASS |

## Known Gaps & Workarounds

None for `zorphy_migrator`.
