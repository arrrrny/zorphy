# TDD Test List — 1060

Feature: a generic dispatch node (a `@ZorphyUnion`/`@ZorphyEntity`/
`@ZorphyState` root) emits the ZRP-009 `fromWire<T>` / `toWire` codec and
forwards its codecs positionally to the generic leaf it routes to, without
changing the ZRP-009 signature. A generic `@ZorphyEntity` is diagnosed, and
the entity descriptor stays entity-only.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A generic union root dispatches `fromWire<T>` to its generic leaf and round-trips `toWire` | `zorphy/test/release/wire_capability_matrix_test.dart` (`generic union honors the matrix (#1060)`) | COMPLETE |
| 2 | A nullary generic leaf decodes through the root | same | COMPLETE |
| 3 | An unknown discriminator is a `BoundaryErr`, never a throw | same | COMPLETE |
| 4 | A non-generic intent root keeps its pre-#1060 static dispatch (the generic leaf is not routed without decoders) | same (`intent descriptor honors the matrix (#844)`) | COMPLETE |
| 5 | `@ZorphyEntity` on a class with type parameters reports `ZORPHY_W002` with the exact message and the fix suggestion | `zorphy/test/support/project_validator_test_suite.dart` (run by `test/cli/services/project_validator_test.dart` and `test/runtime/project_validator_test.dart`) | COMPLETE |
| 6 | A generic `@ZorphyValue` / `@ZorphyState` is not reported | same | COMPLETE |
| 7 | The entity descriptor generator still skips generic nodes | `zorphy/test/runtime/entity_descriptor_generator_test.dart` (`non-roots, non-entities, generics and key-less nodes are skipped`) | COMPLETE (unchanged, re-run) |

## Not in this PR (named, not silently dropped)

- **A generic `<Entity>Patch<T>` / `descriptor<T>`.** Rejected by Decision B:
  the registry keys persisted descriptors by closed runtime type.
- **A full `dart test -j 2`.** Deferred to the merge gate per the brief §5
  (the merge task is the fleet's only whole-suite owner).
