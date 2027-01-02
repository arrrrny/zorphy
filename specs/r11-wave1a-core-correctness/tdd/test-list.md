# Test List — r11 Wave 1A Core Correctness

- [x] `G1`: `zorphy_migrator/test/version_test.dart` (`packageVersion` matches `pubspec.yaml`) + `bash scripts/check_version_sync.sh`
- [x] `G2` / `TDD3`: `zorphy_annotation/test/zorphy_query_predicates_test.dart` (asymmetric diamond DAG `maxDepth` rejection + 30-layer diamond linear-time positive)
- [x] `G3` / `TDD1`: `zorphy/test/emission/entity_descriptor_generator_test.dart` (sibling fields of same nested type + self-referential cycle guard)
- [x] `G4`: `zorphy/test/contract_test/zorphy_contract_extractor_helpers_test.dart` (`@ZorphyField(wireName:)` precedence over `@JsonKey(name:)` + strip all leading `$`)
- [x] `G5`: `zorphy/test/contract_test/zorphy_contract_extractor/field_extraction_test.dart` (forward `includeInDigest`/`isIgnored` on enum, List, Set, Map, nested Zorphy fields)
- [x] `G7`: `zorphy/test/parser/hierarchy_resolver_test.dart` (2-node and 3-node pure inheritance cycles emit diagnostics)
- [x] `G13`: `zorphy/test/parser/hierarchy_resolver_test.dart` (E007 dedup keys on normalized `nodeName` + path) + strict XML parse of `zorphy/mutation-scope.xml`
