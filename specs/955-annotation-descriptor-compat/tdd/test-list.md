# TDD Test List — 955: base descriptor scalar-accessor compatibility

Feature: `ZorphyEntityDescriptor<T>` keeps the scalar `principalKeyField` /
`principalKeyOf` call sites source-compatible for a fresh consumer. 3.3.3 moved
them onto `ZorphySingleKeyDescriptor<T>` in a PATCH release, which broke every
generic caller typed on the base (a published kernel among them).

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A generic function typed on the BASE descriptor compiles while reading `principalKeyField` / `principalKeyOf`, and a scalar descriptor answers through `principalKeyFields.single` | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` (`a single-key descriptor answers through the base type`) | DONE |
| 2 | A composite descriptor answers the legacy accessors with a named `UnsupportedError` naming the entity and its components instead of silently reading half an identity | same file (`a composite descriptor names the identity it cannot reduce`) | DONE |
| 3 | A fresh consumer package depending on the workspace annotation resolves and compiles the legacy surface, so removing it again is a red CI step | `scripts/check_lockstep_consumer.sh` (CI Gate workflow) | DONE |

## Not in this PR (named, not silently dropped)

- **Retracting 3.3.3 on pub.dev.** A publisher action on the pub.dev website,
  not a repository change; until it is done a `^3.3.x` caret can still select
  the broken 3.3.3 for an already-pinned lock.
- **`zuraffa_codegen` dev.16's own compile failure.** Its `eagerSingletons` /
  `capabilities` mismatch against the kernel is arrrrny/zuraffa_codegen#340, a
  different lockstep break in another repo; the annotation shim cannot fix it.
- **Republishing `zuraffa_core`.** The issue's option 3 is downstream work; this
  PR restores the base surface so its current constraint compiles again.
