# TDD Test List — 962: descriptor shim follow-up

Feature: the `ZorphyScalarKeyAccess` source-compatibility shim added by #958
keeps its static-resolution contract documented, names its failure modes, and
is deprecated toward the composite-safe API; the lockstep consumer gate stops
duplicating the annotation's SDK constraint.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | An EMPTY identity is refused as "declares no principal key", never reported as a composite one | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` (`an empty identity is named as empty, never composite`) and the runtime kill set `zorphy/test/runtime/entity_descriptor_base_compat_test.dart` | DONE |
| 2 | A NULL principal-key value is refused with a named `UnsupportedError`, not a `TypeError` | both files above (`a null identity value is refused by name, not a TypeError`) | DONE |
| 3 | An identity field with no value extractor is refused with a named `UnsupportedError`, not a null-check crash | `zorphy_annotation/test/zorphy_entity_descriptor_test.dart` (`an identity field without a value extractor is refused by name`) | DONE |
| 4 | The shim members are `@Deprecated` toward `principalKeyFields` / `encodeKey` / `keyDigest`, and the extension documents that it resolves on the STATIC type (a base-typed reference reads `principalKeyFields`, not a subtype's `principalKeyField` override) | `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart`; analyzer evidence in the cycle log | DONE |
| 5 | The lockstep consumer gate derives its SDK floor from `zorphy_annotation/pubspec.yaml` instead of hardcoding a copy, and fails if the constraint cannot be read | `scripts/check_lockstep_consumer.sh` (CI Gate workflow) | DONE |

## Not in this PR (named, not silently dropped)

- **Changing the shim's static resolution.** The extension cannot honor a
  subtype's `principalKeyField` override without re-widening the base interface
  (the source break #955 restored compatibility for) or runtime type
  dispatch. The review note asked for a doc line; the contract is documented
  and left unchanged.
