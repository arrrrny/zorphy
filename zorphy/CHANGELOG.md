## [Unreleased]

Version-locked with `zorphy_annotation` 3.0.5 and `zorphy_migrator` 3.0.5. The
emitters are unchanged; the fix they depend on lands in `zorphy_annotation`.

### Fixed

- Generated `operator ==` / `hashCode` for a collection field now compare and
  hash CONTENTS at every level, not just the outer one. The emitters already
  route those fields through `ZorphyCollections.equals` / `.hash` (#285,
  #294); that entry point was forwarding to the shallow patch-diff helpers, so
  a nested collection compared by identity. A `@ZorphyValue` with a
  `Map<String, Object?>` payload therefore compared unequal to an identical
  value rebuilt by its own wire codec — `fromWire(toWire(v)) != v` for any
  payload carrying a nested map or list — and `value == value.copyWith()`
  could fail for a nested structure.

### Tests

- `test/generation/nested_collection_equality_test.dart` executes the
  production `ArchetypeComposer` output for an entity with
  `Map<String, Object?>` and `List<Map<String, Object?>>` fields and proves
  equality, hashing and the wire round trip on the generated code, not on the
  helper in isolation. It fails on 3.0.4.

