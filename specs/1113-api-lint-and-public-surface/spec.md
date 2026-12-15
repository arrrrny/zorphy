# 1113 — strict analysis + public-API goldens + public-surface leaks

Issue: arrrrny/zorphy#1113 (chore, lint, public API).

## What changes

1. `zorphy_annotation/` gets a strict `analysis_options.yaml` (strict casts,
   raw types, inference + the generator package's correctness lints) and every
   new diagnostic is resolved.
2. `zorphy_migrator/analysis_options.yaml` gets the same strict flags and
   lints; it analyzes clean.
3. `api.txt` public-API goldens are committed for `zorphy_annotation` and
   `zorphy_migrator`, with a golden test per package and a CI `--check` step.
4. The exported `zorphy` surface stops naming `lib/src/` types
   (`ContractTestAstEmitter`, `ZorphyContractExtractor`, `ZorphyNodeIr`),
   stops exporting the internal `wire_kind.dart` and the deprecated
   `package:meta` members, moves the `VersionChecker` test seam out of the
   public CLI barrel, and renames the `json_to_entity.dart` `EntityResult` to
   `JsonEntityResult` so it no longer collides with the CLI's `EntityResult`.
5. `shared_part_builder` no longer suppresses `UNNECESSARY_CAST` in emitted
   parts; a rich generated fixture analyzes clean without the suppression.

## Acceptance criteria (from the issue)

- [x] Add strict `analysis_options.yaml` to `zorphy_annotation/` and
  `zorphy_migrator/` and resolve all new diagnostics.
- [x] Add `api.txt` goldens and CI checks for `zorphy_annotation` and
  `zorphy_migrator`.
- [x] Hide/remove `(non-public)` `src/` types from public signatures, stop
  re-exporting deprecated `package:meta` symbols, fix `onClientClosed`
  visibility and `EntityResult` name collision, and coordinate a clean public
  surface for `WireKind` if needed by `zuraffa_core`.
- [x] Eliminate emitted `unnecessary_cast` cases and remove
  `// ignore_for_file: UNNECESSARY_CAST` from `_withLintHeader`.
