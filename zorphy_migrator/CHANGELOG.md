## [5.0.1] - 2027-01-02

### Changed

- Lockstep release 5.0.1 with `zorphy` and `zorphy_annotation`; internal
  `zorphy_annotation` floor raised to `^5.0.1`, dev dependency
  `zuraffa_mutation_gate` moved to `^0.20.7`, and coverage tests added in
  #1762.

## [5.0.0] - 2027-01-01

### Breaking

- Lockstep with `zorphy_annotation` 5.0.0: the bare `Field` query class is
  removed in favor of `ZorphyDescriptorField` (#1746/#1747). Migrated
  query declarations must use `ZorphyDescriptorField`.

## [4.0.0] - 2026-12-30

### Changed

- Version bump to 4.0.0 (lockstep with `zorphy` / `zorphy_migrator`).
- The supported generated-part floor is 3.8.1 (#1669): migrated sources must
  be 3.8.1+-shaped. The annotation base-typed wire/digest calls reject
  pre-floor parts with a named error (see `zorphy_annotation`'s 4.0.0 entry).

## [3.11.8] - 2026-12-29

### Change
- Lockstep release 3.11.8 with zorphy and zorphy_annotation; no migrator API change (internal constraint floor for dependents raised to ^3.11.8 per #1226)

## [3.11.7] - 2026-12-27

### Change
- Lockstep release 3.11.7 with zorphy and zorphy_annotation; no migrator API change (internal constraint floor for dependents raised to ^3.11.7 per #1226)

## [3.11.6] - 2026-12-27

### Change
- Release 3.11.6

## [3.11.5] - 2026-12-26

### Change
- fix(zorphy): format generated parts at >=3.13 so emitter output matches repo dart format canonical (#1363, closes #1358)
## [3.11.4] - 2026-12-25

### Change
- 3.11.4: mutation tooling refresh (zuraffa_mutation_test 2.0.7, zuraffa_mutation_gate 0.19.0), file decompositions and repair fixes, lock/scope refreshes.
## [3.11.3] - 2026-12-24

### Fixed

- **An archetype's bases are matched by declaring library**, and a refusing
  check is isolated (#1310, #1311, #1312, #1314, #1316, #1317).
- **Ladder-extension cheap rung** for fast fixed test files (#1303).
- Format the format-gate fixtures.

### Changed

- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.6.

## [3.11.2] - 2026-12-23

### Added

- **`@ZorphyIntent` digests are scoped by identity, with `includeInDigest`
  opting a field in (#1273).**
- **Nested index paths, field wire options and union generic lowering are
  implemented (#1275).**

### Fixed

- **The parser accepts imported `@ZorphyValue`/`@ZorphyUnion` intent fields**
  and aligns `dynamic` (#1272, #1277).
- **`@ZorphyIntent` collection fields are snapshotted (#1280).**
- The hierarchy resolver is split back under the 350-LOC ceiling.

### Changed

- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.5 and
  `zuraffa_mutation_gate` 0.18.7.

## [3.11.1] - 2026-12-23

### Added

- **`ZorphyEntityDescriptor` gains reflection-free `patchFromWire` and
  `keyDigestFromKey` (#1274).**

### Changed

- The test-coverage floor is ratcheted to 98.0 after a measured 98.45%.
- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.4 and
  `zuraffa_mutation_gate` 0.18.6.

### Fixed

- `zorphy/api.txt` is regenerated for the merged descriptor surface.

## [3.11.0] - 2026-12-22

### Added

- **An imported generated union root resolves through its spec (#1257).**
- **A foreign-package archetype field seeds through its MockData**, judged by
  assignability to the field type (#1262, #1263).

### Changed

- Three modules are decomposed under the 350-LOC ceiling (#1250), and the
  hierarchy resolver is split into parts (#1265).
- Shared dev dependencies move to `zuraffa_mutation_test` 2.0.3,
  `zuraffa_mutation_gate` 0.18.5 and `benchmark_harness` 2.4.1.

### Fixed

- **The docs build reports INCONCLUSIVE-OFF-HOST on an older host Node (#1246).**
- **The tdd gate reads the unchanged-test lock without a SIGPIPE-prone
  pipeline (#1267).**
- **`print()` diagnostics are routed through logging and an injectable sink
  (#1269).**

## [3.10.2] - 2026-12-21

### Fixed

- **A union field keeps its sealed type and its GraphQL codec (#1238).**
- **A covariant-narrowed lens setter arm is cast to the leaf type (#1239).**
- **The patch copyWith carrier drops an unnecessary nullable cast (#1236).**
- **Builder output is a dart format fixed point for SDK 3.11 colocated parts (#1232).**
- **The internal annotation floor is raised to the release and gated (#1226).**

### Changed

- **ci: the local gate declares its 10800s budget (#1234).**

## [3.10.0] - 2026-12-20

### Fixed

- **Discovery and `--apply` writes are safe on hostile trees (#1204).** Discovery does not follow symlinks, prunes VCS/tool/build directories, and bounds `part of` header reads to 8 KiB. Every rewrite is prepared before any file changes, and apply uses sibling temporary files plus atomic renames while preserving permission bits.

### Changed

- **CLI failures use typed handling (#1189).** Bare catches were replaced with explicit exception handling at the CLI boundary.
- **The analyzer and mutation infrastructure moved to the shared baseline (#1208, #1184, #1192, #1216).** The package uses the A+ lint configuration and `zuraffa_mutation_test` 2.0.0 with `zuraffa_mutation_gate` 0.18.0; exclusion, ratchet, and tree-guard behavior belongs to the shared gate.
- Version-locked release with `zorphy` and `zorphy_annotation` 3.10.0.

## [3.9.6] - 2026-12-17

### Change
- version-locked release with zorphy 3.9.6

## [3.9.5] - 2026-12-16

### Change
- skip the no-op Object cast in a promoted field's copyWith carrier

## [3.9.4] - 2026-12-16

### Change
- skip the no-op Object? field cast so --fatal-infos stays clean

## [3.9.3] - 2026-12-16

### Change
- follow barrel exports in the same-package closure
## [3.9.2] - 2026-12-15

### Change
- emission fixes, a green sweep baseline and the release gate
## [3.9.1] - 2026-12-14

### Change
- emit the zorphy wire annotation and resolve a kept @JsonKey
## [3.9.0] - 2026-12-14

### Changed

- Lockstep release with `zorphy` 3.9.0; no API change in this package. The
  migrator stays active and version-locked with `zorphy` and
  `zorphy_annotation` (#1027).

## [3.8.5] - 2026-12-14

### Change
- intent discriminator validation and the tag local
## [3.8.4] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.4; no API change in this package.

## [3.8.3] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.3; no API change in this package.

## [3.8.2] - 2026-12-13

### Changed

- **The v3 migration marks the opt-in wire capability.** A migrated part that
  declares a `toWire` now adds `ZorphyBoundedWireEncodable` to its `implements`
  clause, matching the memberless archetype bases (zorphy #1056 / #1063).
- **A declared non-`$` interface is preserved** when a class is migrated (#1067 /
  #1070), and the intent digest is generated only where the opt-in capability is
  declared.
- Lockstep release with `zorphy` 3.8.2; no API change in this package.

## [3.8.1] - 2026-12-13

### Changed

- Lockstep release with `zorphy` 3.8.1; no API change in this package.

