# TDD Test List — 460: wire_kind.dart mutation coverage

Feature: evaluate every mutant generated for `zorphy/lib/src/emission/wire_kind.dart`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:----------|-----------|--------|
| 1 | Every `WireKind` keeps its exact unique matrix key and enum order | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 2 | `allWireKindKeys` derives the complete key set | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 3 | Boundary and patch classifier sets preserve exact members | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 4 | Seed classifier set preserves exact members | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 5 | `recognizedWireKindKeys` is the union of all classifier sets | `zorphy/test/runtime/wire_kind_evaluated_test.dart` | DONE |
| 6 | Final format-aware sweep kills every generated mutant | `.dart_tool/wire-kind-final/mutation-test.xunit.xml` | PENDING |
