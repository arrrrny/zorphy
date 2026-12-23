# Spec 1275 — nested index paths, field wire options, generic `$`-lowering

Issue: arrrrny/zorphy#1275 (P1). This file records the assessment; the issue
body is the authoritative contract.

## Problem

1. `@ZorphyIndex` only accepts top-level `Symbol`s, so a nested value field
   (`PriceSnapshot.current.observedAtMillis`) cannot be indexed without
   hoisting it or hand-constructing a `ZorphyField`.
2. `@ZorphyField` only supports `wireName` and `ignore`: there is no
   `includeIfNull` (wire no-churn) and no `unknownEnumValue`
   (forward-compatible enum decoding).
3. A `@ZorphyUnion` redirecting factory lowers the `$` of its parameter TYPE
   but splices a DEFAULT expression verbatim, so a default
   `const <$SlotBinding>[]` names a class the generated library does not
   declare.

## Remediation (as implemented)

- `ZorphyIndex.path(List<String> paths, {String? name, bool unique = false})`
  in `zorphy_annotation`; the parser reads the paths as ordered components;
  `HierarchyResolver` and `ProjectValidator` validate each path against
  nested `@ZorphyValue` getter chains (`ZORPHY_E007` otherwise);
  `EntityDescriptorGenerator` emits one nested `ZorphyField` per path with an
  RFC 6901 pointer (`/current/observedAtMillis`) and a `copyWith` write
  bridge.
- `ZorphyField.includeIfNull` / `ZorphyField.unknownEnumValue` carried
  through `ZorphyFieldIr` and `BoundaryField`. `toWire` honors
  `includeIfNull`; `fromWire` resolves an unrecognized enum name to the
  fallback in tolerant mode (through `ZorphyPatchWire`), while strict mode
  keeps the violation.
- The union factory default value is routed through the token-aware variant
  rewriter, so `$`-prefixed type names inside type arguments are lowered while
  `$` inside a string literal survives.

## Acceptance criteria (1:1 with the issue checklist)

- [x] `@ZorphyIndex.path(['current.observedAtMillis'])` generates an index
      usable by `ZfaStore` range queries without hoisting
      `observedAtMillis`.
- [x] `@ZorphyField(includeIfNull: false)` omits `null` keys on `toWire()`;
      `@ZorphyField(unknownEnumValue: ...)` decodes unrecognized wire enum
      strings in tolerant mode without failing the whole object.
- [x] `factory $DocumentLink.followUp({List<$SlotBinding> slots}) =
      $FollowUpLink;` emits valid `List<SlotBinding>` (and a default
      `const <$SlotBinding>[]` lowers to `const <SlotBinding>[]`).

Evidence per item: `tdd/cycle-log.md`, the probe in
`zorphy/test/emission/issue_1275_index_field_union_test.dart`, and the PR
body.

## Out of scope (named)

- `ZfaStore` itself lives in `arrrrny/zuraffa_core`, a downstream repo that is
  not runnable here; the descriptor surface it consumes is this PR's
  deliverable (the same boundary spec 996 drew).
- Element-level enum fallback inside collections: `unknownEnumValue` is one
  constant for the field; applying it to every collection element would hide a
  wrong element type.
