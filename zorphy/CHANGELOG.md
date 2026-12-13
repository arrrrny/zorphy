## [3.8.2] - 2026-12-13

### Added

- **`migrate_v3` bridges legacy field wire metadata to `@ZorphyField`
  (#1069).** `@JsonKey(name: …)` on a member of a Zorphy archetype is
  rewritten to `@ZorphyField(wireName: …)`, `ignore:` is carried over, and a
  `@JsonKey` option the first-party annotation does not have is dropped with a
  `// TODO(zorphy-migrate):` comment naming it. A Zorphy file that still
  carries `@JsonKey` on a non-Zorphy declaration gains the explicit
  `package:json_annotation` import, so the 3.9.0 removal of
  `zorphy_annotation`'s re-export cannot break it (#1027).

## [3.8.1] - 2026-12-13

### Fixed

- **The migration hierarchy walk is bounded.** `V3Codemod`'s entity-hierarchy
  classification guarded its worklist with `if (seen.add(next)) { ... }`, a
  shape whose inversion — exactly one of the mutants the sweep generates —
  re-pushed every visited neighbour forever, so `pending` and `component` grew
  until the host ran out of memory. The walk now guards on the already-seen
  side (`if (!seen.add(next)) continue;`), whose inversion skips every
  neighbour and terminates, and an explicit bound throws `StateError` naming
  the graph size instead of consuming the machine (#1058). A cyclic hierarchy
  terminates, pinned by a regression test with a 5 s timeout.

