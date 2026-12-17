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

