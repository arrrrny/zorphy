# Chore Implementation: Rewrite the root README to the zuraffa_core lean template

- **Slug**: readme-lean-template
- **Implemented**: 2026-12-01
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

Rewrote `README.md` from top to bottom in the `zuraffa_core` shape, removing the
expired launch-promo banner, the sponsor/advertising block, the emoji headings and
the Freezed marketing table, and correcting the architecture it documented: Zorphy 3
writes one **colocated** part per library as a plain `build_to: source` output, not
the `lib/_br_/` mirror tree the old README described three times.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `README.md` | replaced | 402 → 470 lines; whole file rewritten |
| `CHANGELOG.md` | modified | new `## [Unreleased]` → `### Documentation` entry recording the rewrite |
| `.specify/chores/readme-lean-template/assessment.md` | added | scoping record |
| `.specify/chores/readme-lean-template/implement.md` | added | this report |

## Diff Highlights

Removed from the top of the file:

```diff
-<!-- ZURAFFA-LAUNCH-PROMO (valid until Dec 1, 2026) -->
-## 🦒 [Zuraffa Browser](https://zuraffa.com) — now live
-🎁 **Launch offer: 6 months free with code `ZURAFFA`** …
-## Sponsor
-[![…](./assets/zikzak-ai.png)](https://zuzu.dev) …
-**Made with 🔥 by the ZikZak AI team for the community and AI agents**
```

Corrected architecture, in four places:

```diff
-- **`lib/_br_/**.part.dart`** - Generated code from the archetype annotations
-  … the builder declares `adds_to_library: true` …
++ Each annotated library gets one colocated part beside it, named after the library.
++ Both are plain `build_to: source` outputs — no mirror tree, no `part of '../../..'`
++ chain to break when a file moves.
```

Corrected analyzer claim:

```diff
-| analyzer 14 support | ✅ `>=13.0.0 <15.0.0` | …
++ Requires Dart `>=3.12.0` and analyzer `^14.0.0` (the analyzer 13.x leg is retired).
```

## Verification

- Commands run: `cd zorphy && dart test test/release/` → **106 tests passed**
  (includes `issue_338_analysis_prerequisite_test.dart`, which pins the
  `## Repository analysis` heading and the generate-before-analyze command order).
- Commands run: `bash scripts/check_version_sync.sh` → `OK: all 3 packages at
  version 3.0.0`.
- Commands run: `bash scripts/check_class_names.sh` → `Class and file naming gate
  passed.`
- Manual checks:
  - Promo sweep: `grep -n "ZURAFFA-LAUNCH-PROMO\|Made with\|## Sponsor\|zikzak\|app-store-badge\|🔥" README.md` → no matches.
    The single remaining `_br_` mention is the deliberate troubleshooting entry
    explaining that layout is retired.
  - Every API name in every snippet checked against source:
    `fromTrusted` (`polymorphic_class_emitter.dart`), `toWire`/`fromWire` →
    `ZorphyBoundaryResult` (`boundary.dart`), `getOrThrow`, `FieldViolation.path`/
    `.expected`/`.actual`, `PatchBase`/`changedPaths`, `Field<E,T>` on
    `<Name>Fields` + `FieldOps` (`eq`/`neq`/`lt`/`lte`/`gt`/`gte`/`isIn`/`filter`/
    `has`), `StringFieldOps.contains`, `FieldSortOps.asc`/`desc`, `And`/`Or`,
    `Filter.matches`, `ZorphyEntityDescriptor` members, and `descriptor` as the
    emitted static name (`entity_descriptor_generator.dart:127`).
  - All 11 documented CLI commands verified present in `zorphy/bin/zorphy_cli.dart`;
    all 4 documented MCP tools verified in `zorphy_mcp_server.dart`.
  - Install snippet keeps the exact `zorphy_annotation: ^3.0.0` / `zorphy: ^3.0.0`
    line shape that `scripts/publish.sh:232-233` rewrites with `safe_sed`.

## Deviations from Assessment

- The assessment listed the Freezed comparison table as marketing to remove. It was
  removed as planned, and the freezed migration *instructions* were kept — they are
  functional documentation for `zorphy_migrator`, not promotion.
- The assessment proposed correcting `website/docs/migrating-from-freezed.mdx:53`
  as a follow-up. Left untouched, as scoped: that site has no deploy workflow since
  `#531` deleted `deploy-website.yml`, so an edit there would be unobservable.
- Added a root `CHANGELOG.md` entry, which the assessment listed as likely but not
  certain. Taken because the repo keeps a root changelog for user-visible docs
  changes and publishes from it.

## Follow-ups

- `website/docs/migrating-from-freezed.mdx:53` still claims the `lib/_br_/` output.
  Needs a separate chore; note that the Docusaurus deploy workflow was removed in
  `#531`, so the published site is frozen at its last deploy until that is restored.
- `assets/zikzak-ai.png`, `assets/app-store-badge.png` and
  `assets/google-play-badge.png` are now unreferenced in the README. They were kept:
  removing sponsor/brand assets is an owner decision, not a docs cleanup.
