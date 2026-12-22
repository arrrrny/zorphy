# TDD Cycle Log — 1272: imported @ZorphyValue/@ZorphyUnion intent fields

Scope: the intent payload encodability verdict and the wire-type reading of an
imported value.
`_intentEncodability` (`resolver_type_helpers.dart`) rejected every
`@ZorphyValue` declared outside `currentLibrary`, and only the `$Spec` form was
recognized at all; `_wireElementTypes` (`node_reader_types.dart`) recorded a
nested wire type only when the WRITTEN type itself declared `fromWire`, so a
`$Spec` field was classified as a scalar and travelled as a raw object.

Files: `zorphy/lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart`,
`zorphy/lib/src/parser/hierarchy_resolver/node_reader_types.dart`,
`zorphy/test/generation/issue_1272_imported_intent_value_test.dart` (new),
`zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`,
`zorphy/test/parser/hierarchy_resolver/node_reader_types_test.dart`.

## Cycle 1 — RED: an imported value is not a canonical intent payload

```bash
cd zorphy
dart test -j 1 test/generation/issue_1272_imported_intent_value_test.dart
```

**RED evidence (commands run from `zorphy/`):**

`dart test -j 1 test/generation/issue_1272_imported_intent_value_test.dart` → `+0 -2: Some tests failed.`

```text
+0 -1: an intent carries imported @ZorphyValue/@ZorphyUnion fields [E]
  ZORPHY_E004: $CheckoutIntent — intent field "seller" has type "SellerKey" with no canonical command wire envelope.
  ZORPHY_E004: $CheckoutIntent — intent field "maybeSeller" has type "SellerKey" with no canonical command wire envelope.
  ZORPHY_E004: $CheckoutIntent — intent field "sellers" has type "List<SellerKey>" with no canonical command wire envelope.
  ZORPHY_E004: $CheckoutIntent — intent field "sellerByRegion" has type "Map<String, SellerKey>" with no canonical command wire envelope.
  ZORPHY_E004: $CheckoutIntent — intent field "payment" has type "PaymentMethod" with no canonical command wire envelope.
+0 -2: the same fields work from a foreign package [E]
  ZORPHY_E004: $CheckoutIntent — intent field "seller" has type "SellerKey" with no canonical command wire envelope.
  ...
+0 -2: Some tests failed.
```

The `SellerKey`/`PaymentMethod` elements ARE the generated classes (the
contract library's part is on disk); the verdict refused them because it only
parsed the `$Spec` annotation, and the `isLocal` guard refused anything from
another library.

## Cycle 2 — GREEN: values are accepted by identity, emitted through their own codec

Fix:

- `_intentEncodability` recognizes a value/union spec AND a generated class
  (through `ZorphyValueBase`/`ZorphyUnionBase`), recurses its payload with the
  visited set (union variants included), and no longer refuses a foreign
  library.
- `_wireElementTypes` records a `@ZorphyValue`/`@ZorphyUnion` spec under its
  CLEAN name, so the boundary codec classifies the field as a nested wire type
  and emits `value.toWire(...)` / `Value.fromWire(..., mode: mode, ...)`.
- `dynamic` is rejected in every position, matching `hasCanonicalJsonForm`.

```bash
cd zorphy
dart test -j 1 test/generation/issue_1272_imported_intent_value_test.dart
```

  → `+2: All tests passed!`

## No-regression slice

```bash
cd zorphy
dart test -j 2 test/parser/hierarchy_resolver \
  test/runtime/hierarchy_resolver_evaluated_test.dart
```

  → `+119: All tests passed!`

```bash
cd zorphy
dart analyze --fatal-infos \
  lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart \
  lib/src/parser/hierarchy_resolver/node_reader_types.dart \
  test/generation/issue_1272_imported_intent_value_test.dart \
  test/parser/hierarchy_resolver/resolver_type_helpers_test.dart \
  test/parser/hierarchy_resolver/node_reader_types_test.dart
```

  → `No issues found!`
