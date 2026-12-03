# Phase 1 Data Model: Kill-Set Non-Regression Guard

## Entities

### ScopedProductionFile
- **path**: repository-relative source path (identity key)
- **inScope**: boolean — present in a mutation scope manifest

### CoverageSnapshot (per revision)
- **revision**: git ref (base or head)
- **files**: map<path, FileCoverage>

### FileCoverage
- **killed**: int — mutants with a killing failure
- **total**: int — mutants generated
- **undetected**: int
- **timeout**: int
- **notCovered**: int
- **killSetAssertions**: int — `test(` + `expect(` count in the file's kill set

### Comparison (per touched scoped file)
- **base**: FileCoverage
- **head**: FileCoverage
- **verdict**: PASS | REGRESSION | SIMPLIFICATION | MISSING_COVERAGE
- **reason**: human-readable string with before/after numbers

## Verdict rules
- MISSING_COVERAGE if base or head entry absent for a touched scoped file.
- SIMPLIFICATION if head.total < base.total (proportional reduction) — PASS.
- REGRESSION if head.killed < base.killed OR head.killSetAssertions <
  base.killSetAssertions (and not SIMPLIFICATION).
- PASS otherwise (adds/strengthens, or zero-mutant both sides).

## Validation
- verdict is deterministic per (base, head, changedFiles).
- No per-file exemption exists; the only non-PASS non-REGRESSION is SIMPLIFICATION.
