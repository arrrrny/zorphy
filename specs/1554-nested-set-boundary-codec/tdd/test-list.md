# TDD Test List — 1554: nested `Set<T>` in the boundary codec

Feature: the boundary codec emits/decodes a nested `Set<T>` element-wise
through a List on the wire, and the matrix rows for the nested set are
executable contract values. RED evidence for each cycle lives in
`tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy/test/release/wire_capability_matrix_test.dart`
(matrix rows; groups `matrix is the contract` and `boundary codec honors the
matrix`).

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | A nested `Set<T>` is carried element-wise through a List on the wire (boundary/patch/seed matrix rows) | the matrix rows for the nested `Set<T>` kind in `_matrix`, exercised by `boundary codec honors the matrix` | COMPLETE |
| 2 | The drift gate still pins every row to an emitter and an executable contract value (no row without a responsible emitter, no Enforced cell without a value) | `covers every field kind the emitters classify (drift gate)`, `every row names the emitter responsible`, `every Enforced cell field is an executable contract value` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of `boundary_codec_emitter.dart`.** The file is
  graded by the merge gate; this PR adds the nested-Set matrix rows, not its
  scope.