---
feature: 1422-mutation-survivors-52089913294
loop: outside-in
spec_criteria: 6
suite_baseline: green
---
# Test List — 1422: mutation survivors exposed by CI run 52089913294 (#1373 / #1375)

Backfilled (issue #392, scope B). The mutation sweeps, survivor counts and
RED/GREEN commands live in `tdd/cycle-log.md`.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| R1 | a qualified `@z.ZorphyIndex.path([...])` resolves like the unqualified index; an unknown field still reports E007 | #1422 | unit | DONE | `zorphy/test/cli/services/project_validator/checks_indexes_helpers_test.dart`, `zorphy/test/cli/services/project_validator/checks_indexes_test.dart` |
| R2 | `ListPatchDelta.diff` compares nested elements by content and exposes its wire shape | #1422 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| R3 | `ZorphyPatchWire.mapKeyOf`/`mapKey` spell every supported key type and refuse ones with no JSON round-trip | #1422 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| R4 | the MCP `more_tools` handlers report missing files, non-map JSON, default entity directory and non-zero `migrate_v3` exits | #1422 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| R5 | foreign contracts in `contract_visibility` are refused or included per their archetype base; local shadows are dropped | #1422 | unit | DONE | `zorphy/test/shared_part_builder/contract_visibility_test.dart` |
| R6 | hierarchy-resolver intent payloads grade imported/foreign pairs field by field and keep the `_typeArguments` guard split | #1422 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`, `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart`, `zorphy/test/parser/hierarchy_resolver/resolve_finalize_test.dart` |

## Inner loop: unit behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| N1 | qualified path index with an unknown field reports E007 naming the missing field; a three-part path resolves at the `>= 3` boundary | #1422 | unit | DONE | `zorphy/test/cli/services/project_validator/checks_indexes_helpers_test.dart` |
| N2 | the `diff()` guard is the single `ListEquality.equals` check; content-equal deltas compare equal across instances and `toWire` carries every op | #1422 | unit | DONE | `zorphy_annotation/test/list_patch_delta_test.dart` |
| N3 | `_mapKeyOf`'s numeric/bool branch reads `key is num \|\| key is bool` with no redundant `int`/`double` disjuncts | #1422 | unit | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| N4 | the output tail keeps the last five lines via the reshaped window; missing-file, non-map JSON, default-directory and non-zero-exit branches are asserted | #1422 | unit | DONE | `zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart` |
| N5 | `_typeIdentifiers` is `RegExp(r'\w+')`; foreign contract concrete, generated-archetype concrete, shadow refusal and no-contract/no-archetype base are each asserted | #1422 | unit | DONE | `zorphy/test/shared_part_builder/contract_visibility_test.dart` |
| N6 | `_typeArguments` splits `endsWith('>')` and `open < 0`; a `$$ForeignPair`/`ForeignPair` fixture enters the generated-pair branch with no E004 | #1422 | unit | DONE | `zorphy/test/parser/hierarchy_resolver/resolver_type_helpers_test.dart` |
| N7 | survivor assertions backfilled across the scoped emitters and utilities (contract AST emitter, descriptor sections, intent/polymorphic emitters, variant scanner, enhanced enum set, v3 codemod, archetype bases, query predicates) | #1422 | unit | DONE | `zorphy/test/cli/commands/entity_commands_test.dart`, `zorphy/test/contract_test/contract_test_ast_emitter/ast_helpers_test.dart`, `zorphy/test/contract_test/contract_test_ast_emitter/descriptor_rows_test.dart`, `zorphy/test/contract_test/contract_test_ast_emitter/union_group_test.dart`, `zorphy/test/contract_test/contract_test_ast_emitter/variant_group_test.dart`, `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart`, `zorphy/test/emission/archetype_composer/walk_helpers_test.dart`, `zorphy/test/emission/entity_descriptor_generator/sections_a_test.dart`, `zorphy/test/emission/entity_descriptor_generator/type_helpers_test.dart`, `zorphy/test/emission/intent_emitter/class_spec_test.dart`, `zorphy/test/emission/intent_emitter/decode_test.dart`, `zorphy/test/emission/polymorphic_class_emitter/class_value_members_test.dart`, `zorphy/test/emission/polymorphic_patch_emitter/wire_stage_encode_test.dart`, `zorphy/test/emission/variant_scanner_test.dart`, `zorphy/test/generation/enhanced_enum_name_set_test.dart`, `zorphy/test/migration/v3_codemod_test.dart`, `zorphy/test/parser/hierarchy_resolver/node_reader_fields_test.dart`, `zorphy/test/parser/hierarchy_resolver/resolve_finalize_test.dart`, `zorphy_annotation/test/archetype_bases_test.dart`, `zorphy_annotation/test/zorphy_query_predicates_test.dart` |
