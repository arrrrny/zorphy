# TDD Test List — 1272: imported `@ZorphyValue`/`@ZorphyUnion` intent fields

Feature: an `@ZorphyIntent` field may name a `@ZorphyValue`/`@ZorphyUnion`
declared in ANOTHER library (same package or a foreign package); the payload is
judged by its own fields and its wire contract is recorded in the field's wire
metadata. Companion to `specs/1272-imported-intent-payloads/tdd/cycle-log.md`;
RED→GREEN evidence lives there.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---|----------|-----------|--------|
| 1 | An imported `@ZorphyValue` field is accepted and round-trips strictly (two resolved libraries, composed and RUN) | `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` | DONE |
| 2 | A foreign-package imported value round-trips and keeps a deterministic digest | `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart` | DONE |
| 3 | `dynamic`, the top type and raw collections stay refused exactly as `canonical_json.dart` refuses them | `zorphy/test/generation/issue_1272_imported_intent_fields_test.dart`, `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | DONE |
| 4 | A `@ZorphyUnion` root is a payload when every variant it dispatches to is one (a multi-variant union with one non-payload variant is refused) | `zorphy/test/parser/hierarchy_resolver_test.dart` | DONE |
| 5 | Resolver verdicts for imported values/unions, generic roots and inherited payload fields | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` | DONE |
| 6 | A prefix-only import keeps its source-written spelling in the field IR and wire metadata | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`, `zorphy/test/parser/declared_type_text_test.dart` | DONE |

## Notes

- Rows 1–2 compose the production emitter output into a program and RUN it, so
  the imported value is proven to encode, decode and replay through the
  boundary codec rather than merely to resolve.
- Row 3 mirrors the `canonical_json` allowlist: a resolver that accepts more
  than the serializer can write turns a source error into a runtime throw.
- `@ZorphyUnion` variant lowering shares the cycle-guarded payload walk with
  values, so a union field and a value field cannot drift apart.
