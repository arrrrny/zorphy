# TDD Test List — 1039: a generic `T` carrying a collection encodes

Feature: a union leaf's generated `toWire()` encodes a `List`, `Set`, `Map` or
`List<archetype>` payload reached through an unbounded type parameter, instead of
throwing `ArgumentError: Unsupported wire value type`, while an unencodable
element or a non-`String` map key still throws. The RED evidence is in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A `List<int>` payload under an unbounded `T` encodes as `[1, 2]` on the wire | `zorphy/test/emission/boundary_codec_emitter_test.dart` (`List, Set, Map and List<archetype> payloads encode`) | COMPLETE |
| 2 | A nested `List<List<String>>` payload encodes element-wise, keeping an empty inner list | same | COMPLETE |
| 3 | A `Set<String>` payload encodes as a wire list in iteration order | same | COMPLETE |
| 4 | A `Map<String, int>` payload encodes as a JSON object | same | COMPLETE |
| 5 | A `List<archetype>` element encodes through its own `toWire()`, not as the live object | same | COMPLETE |
| 6 | A collection carrying an unencodable element still throws `ArgumentError` (the fail-closed promise is not weakened by the recursion) | same | COMPLETE |
| 7 | A non-`String` map key throws `ArgumentError` — a wire map is a JSON object | same | COMPLETE |
| 8 | A nested archetype field is written as `this.field.toWire(depth: …, maxDepth: …)`, not as the live object (already on `master` via #1035; pinned by the fixture) | `zorphy/test/emission/boundary_codec_emitter_test.dart` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A whole-repo mutation sweep.** The change is inside
  `lib/src/emission/boundary_codec_emitter.dart`, which is a declared exclusion
  in `zorphy/mutation-scope.xml`; no scope entry moved.
- **A new scope row or backlog entry.** No source was added under `lib/`.
