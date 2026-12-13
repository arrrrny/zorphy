## [3.8.0] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.0; no API change in this package.

## [3.7.0] - 2026-12-12

### Changed

- Lockstep release with `zorphy` 3.7.0; no API change in this package.

## [3.6.2] - 2026-12-12

### Changed

- Lockstep release with `zorphy` 3.6.2; no API change in this package.

## [3.6.1] - 2026-12-12

### Changed

- Lockstep release with `zorphy` 3.6.1; no API change in this package.

## [3.6.0] - 2026-12-11

### Changed

- Lockstep release with `zorphy` 3.6.0; no API change in this package.

## [3.5.0] - 2026-12-11

### Changed

- Lockstep release with `zorphy` 3.5.0 and `zorphy_annotation` 3.5.0; no API
  change in this package.

## [3.4.0] - 2026-12-11

### Added

- Follows `zorphy_annotation ^3.4.0`.

## [3.3.9] - 2026-12-11

### Change
- The version banner follows the pubspec again: packageVersion is bumped with the manifest (#1005)

## [3.3.8] - 2026-12-11

### Change
- Parity release with `zorphy` 3.3.8 (the enum wire-kind fix in the patch codec).

## [3.3.7] - 2026-12-11

### Change
- mutation-ratchet survivors, annotation hint pins and the CLI version banner

## [3.3.6] - 2026-12-10

### Changed
- Lockstep release with `zorphy` 3.3.6; no source change in this package.

## [3.3.5] - 2026-12-10

### Changed
- Lockstep release with `zorphy` 3.3.5; no source change in this package.

## [3.3.4] - 2026-12-10

### Change
- zorphy 3.3.4 — the base-descriptor shim (#955), the mutation gates, and the parser spread

## [3.3.3] - 2026-12-10

### Change
- zorphy 3.3.3 — gate 0.10.0 and the local runner

## [3.3.1] - 2026-12-07

### Change
- gate adapter gains the census and shard-plan passthrough (--measure-weights, --weights, --emit-shard-plan, --list-scope), matching the zuraffa_core adapter; zuraffa_mutation_gate ^0.5.0

## [3.3.0] - 2026-12-07

Released in lockstep with `zorphy` 3.3.0. No API change in this package.

## [3.2.2] - 2026-12-07

Version-locked with `zorphy` 3.2.2 and `zorphy_annotation` 3.2.2. No functional
change in this package — it inherits the refreshed `zorphy_annotation: ^3.2.2`
constraint.

## [3.2.1] - 2026-12-07

Version-locked with `zorphy` 3.2.1 and `zorphy_annotation` 3.2.1. No functional
change in this package — it inherits the refreshed `zorphy_annotation: ^3.2.1`
constraint.

## [3.2.0] - 2026-12-07

Version-locked with `zorphy` 3.2.0 and `zorphy_annotation` 3.2.0. No functional
change in this package — it inherits the refreshed `zorphy_annotation: ^3.2.0`
constraint and the regenerated lockfile.

## [3.1.0] - 2026-12-06

Version-locked with `zorphy` 3.1.0 and `zorphy_annotation` 3.1.0. Breaking
change: the SDK floor is raised to `>=3.13.0 <4.0.0` (was `>=3.12.0`) (#810).
No functional change in this package — it inherits the refreshed
`zorphy_annotation: ^3.1.0` constraint and the regenerated lockfile.

## [3.0.5] - 2026-12-06

Version-locked with `zorphy` 3.0.5 and `zorphy_annotation` 3.0.5. No functional
change in this package — the migrator inherits the refreshed
`zorphy_annotation: ^3.0.5` constraint and the regenerated lockfile.

## [3.0.4] - 2026-12-05

Version-locked with `zorphy` 3.0.4. No functional change in this package — the
migrator inherits the refreshed `zorphy_annotation: ^3.0.4` constraint and the
regenerated lockfile.

## [3.0.3] - 2026-12-03

Version-locked with `zorphy` 3.0.3. No functional change in this package — the
migrator inherits the refreshed `zorphy_annotation: ^3.0.3` constraint and the
regenerated lockfile.

## [3.0.2] - 2026-12-03

Version-locked with `zorphy` 3.0.2. No functional change in this package — the
migrator inherits the refreshed `zorphy_annotation: ^3.0.2` constraint and the
regenerated lockfile.

## [3.0.1] - 2026-12-02

Restored here: 3.0.1 was published to pub.dev without a changelog entry, tag or
GitHub release on `master`. The entry below is the published package's own
record.

Version-locked with `zorphy` 3.0.1. No functional change in this package — the
migrator inherits the `zorphy_annotation: ^3.0.0` constraint and the refreshed
lockfile.

## [3.0.0] - 2026-11-30

### Change
- Release 3.0.0

## [3.0.0-dev.10] - 2026-11-30

### Change
- **100% mutation merge gate (#423, AC3 of #415).** No migrator runtime change: the new `mutation_gate` CI job (ci.yaml + dart.yml) + `scripts/mutation_gate.sh` enforce the 100% mutation kill on the runtime scope (`zorphy/mutation-scope.xml`, the #395 scope) for every PR, fail-closed below 100%. Moves with `zorphy` / `zorphy_annotation` toward the `3.0.0-dev.10` TDD-gate publish (#397).
- **SDK floor raised to `>=3.12.0 <4.0.0` (was `>=3.11.0`) (#365).** Moves with `zorphy` / `zorphy_annotation` (the 3.11.0 floor was unsatisfiable for the generator's build/test workflow). 3.13.3 and stable stay supported.

## [3.0.0-dev.8] - 2026-11-28

### Change
- lib/src tree-diff release guard (#358); cost_guards self-skip under host overload (#359); carries public merge API export from dev.7, unblocks zuraffa#2216

## [3.0.0-dev.7] - 2026-11-28

### Change
- restore smart-merge module (#348/#355); ban Impl class/file names (#341); unblocks zuraffa#2212

## [3.0.0-dev.6] - 2026-11-28

### Change
- concrete-enum toJson fix (#336); collection diff equality + nested-nullable decode (#339); enterprise remediation + hygiene

## [3.0.0-dev.5] - 2026-11-27

### Change
- ZorphyNested, fromJson/toJson aliases, enum boundary wire, colocated .zorphy.dart (retires _br_), wire-capability matrix, stacked-PR integrity, clean-checkout release gate

## [3.0.0-dev.4] - 2026-11-27

### Change
- ZorphyField.asObject erasure + static registry (#301), ZorphyNested (#303), union factory fixes, autoId removal (#300)

## [3.0.0-dev.3] - 2026-11-26

### Documentation (#275, ZRP-006)

- No migrator code change in this release. The `migrate` subcommand already
  emits the zero-preset v3 archetypes and strips every `preset:` / `generate*`
  argument (3.0.0-dev.2); the README and website documentation pass (#275)
  describes the same v3 target surface the codemod produces.

## [3.0.0-dev.2] - 2026-11-26

### Changed (BREAKING — v3.0.0)

- **`lean` subcommand removed (#233).** The v3 zero-preset archetypes have no
  presets to minimize, so the `lean` subcommand and its detector are gone. The
  `migrate` subcommand now emits the zero-preset v3 archetypes
  (`@ZorphyEntity(principalKey: #id)` / `@ZorphyValue()` / `@ZorphyUnion()`)
  instead of `@Zorphy(preset: …)`, and the smoke corpus validates migration
  into the v3 surface rather than back into the legacy one.

### Change

- Version aligned with the `zorphy` 3.0.0 major. The `migrate` subcommand's
  output changed with this major (see Changed above): it now emits the
  zero-preset v3 archetypes instead of `@Zorphy(preset: …)`.
- A package-root target also scans `test/` and `integration_test/`, since a
  feature used only by tests still has to be generated, and skips generated
  shared parts under `lib/_br_/` so generated code cannot skew the scan.

## [0.2.4] - 2026-09-18

### Change

- Version bump for zorphy 2.4.3 ecosystem release (no migrator changes).

## [0.2.3] - 2026-09-18

### Change

- Version bump for zorphy 2.4.2 ecosystem release (no migrator changes).

## [0.2.2] - 2026-09-18

### Change

- Version bump for zorphy 2.4.1 ecosystem release (no migrator changes).

## [0.2.1] - 2026-09-13

### Change

- Version bump for zorphy 2.4.0 ecosystem release (no migrator changes).

## [0.2.0] - 2026-08-16

### Feat

- `@ExchangeableObject` / `@ExchangeableEnum` dialect: migrate custom codegen
  models (flutter_inappwebview forks, e.g. zikzak_inappwebview) that do not
  use Freezed — value objects become
  `@Zorphy(kind: ZorphyKind.valueObject, generateJson: true,
  generateCompareTo: true)` entities, class-based enums become plain Dart
  enums, the codegen `_` suffix is stripped, constructor defaults become
  `@JsonKey(defaultValue:)`, and sibling references drop the `_` suffix
  (closes zorphy #86)
- `@ExchangeableObjectMethod`/`@ExchangeableObjectProperty`/
  `@ExchangeableObjectConstructor` members, non-constructor fields, and enum
  wire values that do not map onto a plain enum are reported as manual —
  never silently dropped
- A directory with no detected models now warns and exits 1 instead of
  reporting a clean (no-op) migration

## [0.1.0] - 2026-07-30

### Feat

- Initial release: freezed → zorphy codemod using resolved AST analysis (`AnalysisContextCollection`, analyzer 14)
- Converts simple classes, sealed unions (`$$Base` + `$Variant` subtypes), `fromJson`/`toJson` (`generateJson: true`), `@Default` (→ `@JsonKey(defaultValue:)`), `@JsonKey` (preserved), and rewrites `$`-prefixed sibling type references
- Lean-preset inference for classes that only use lean features
- CLI: `migrate <path>` with `--dry-run` (default), `--apply`, `--report <file>`, `--fail-on-manual`; exit codes 0/1/2
- Markdown migration report: converted classes, manual-attention items with `file:line`, post-migration instructions
- Golden-fixture test suite + 11-class end-to-end smoke test (migrate → `build_runner build` → `dart analyze` clean against zorphy 2.0)
