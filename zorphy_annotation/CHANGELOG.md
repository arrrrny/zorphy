## [Unreleased]

Version-locked with `zorphy` 3.0.5. One behaviour fix: generated value equality
for a collection field is now deep at every level.

### Fixed

- `ZorphyCollections.equals` / `ZorphyCollections.hash` — the pair every
  generated `operator ==` and `hashCode` routes a collection field through —
  forwarded to the SHALLOW patch-diff helpers. Their map and list branches
  compare a nested value with `!=`, i.e. by identity, so a field holding a
  nested collection was never value-equal: a `Map<String, Object?>` payload
  carrying `{value: {receipt: r1}}` printed identically and compared unequal
  straight after a JSON round trip, and `value == value.copyWith()` failed for
  a nested structure. The entry point now compares and hashes deeply, and the
  comparator gained the `Set` branch the shallow helper had (a set of rebuilt
  nested collections compared by identity before, and `Set.contains` hashes by
  `==`). Equal values hash equal again.
- The shallow pair (`zorphyCollectionEquals` / `zorphyCollectionHash`) is
  UNCHANGED: it still backs the patch-diff emitters, where comparing the outer
  layer is what a diff wants and a nested difference degrades to a conservative
  extra op rather than a wrong answer.

