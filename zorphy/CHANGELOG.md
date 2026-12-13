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

