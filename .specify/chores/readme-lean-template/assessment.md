# Chore Assessment: Rewrite the root README to the zuraffa_core lean template

- **Slug**: readme-lean-template
- **Created**: 2026-12-01
- **Source**: https://github.com/arrrrny/zorphy/pull/531 (merged) + https://github.com/arrrrny/zorphy/issues/497
- **Verdict**: in scope
- **Size**: medium

## Report

`#497` asked for two things: (1) **rewrite `README.md`** lean and comprehensive in the
spirit of `zuraffa_core`'s README, dropping the stale launch-promo banner and expired
marketing copy; and (2) sweep the root doc clutter and add a root `CHANGELOG.md`.

PR `#531` (merged 2026-12-01, merge commit `93d178c`) delivered part 2 — it deleted the
nine root clutter files and added `CHANGELOG.md` — but touched `README.md` only to
repoint a single link (1 insertion, 1 deletion). The README itself was never rewritten.

`#497`'s own acceptance criteria still read, unchecked:

> - [ ] `README.md` rewritten — lean, accurate, comprehensive; no expired promo/marketing.

So the gap is the whole of item 1.

### What the README still carries

- A `ZURAFFA-LAUNCH-PROMO` HTML comment plus a "🦒 Zuraffa Browser — now live" banner,
  a hero image, an App Store link and a **`ZURAFFA` promo code offer**, self-labelled
  "valid until Dec 1, 2026".
- A `## Sponsor` block: a `zikzak-ai.png` logo link, a "Sponsored by ZikZak AI" badge,
  two app-store badge images, and a paragraph promoting an unrelated shopping app.
- Emoji section headings throughout (`## 📖 Documentation`, `## ✨ Features`, …) and a
  `**Made with 🔥 by the ZikZak AI team**` footer.
- A `## ⚖️ Zorphy vs Freezed` comparison table (marketing framing).

### What the README gets factually wrong

The README documents a **superseded architecture** that the constitution explicitly
rejects (`AGENTS.md` §1: "the pre-merge draft … is **superseded and rejected** — do not
implement it"):

| README claim | As-built reality |
| --- | --- |
| `## 📝 Naming Conventions` → "`lib/_br_/**.part.dart` … the builder declares `adds_to_library: true`" | `zorphy/lib/src/shared_part_builder.dart:25-40` — a plain `build_to: source` output; the `_br_/` mirror tree is what `#309` retires |
| Quick Start comment: "emits a shared part under `lib/_br_/`" | Same; real output is `<library>.zorphy.dart` (or `.g.dart` for CLI scaffolds) colocated with the source |
| Troubleshooting: "the shared part under `lib/_br_/` is regenerated" | Same |
| Migration §1: "3.0 emits one shared `<library>.part.dart` under `lib/_br_/`" | Same |
| Freezed table: "analyzer 14 support ✅ `>=13.0.0 <15.0.0`" | `zorphy/pubspec.yaml:11` pins `analyzer: ^14.0.0`; the 13.x leg is retired |

`website/docs/migrating-from-freezed.mdx:53` carries the same `_br_/` claim.

### What the zuraffa_core template looks like

`zuraffa_core/README.md` (438 lines) is structured as: title + CI badge → one-line
thesis → a runnable snippet → a "Part of the … stack" pointer → horizontal rule →
**Contents** TOC → why-this-exists → install → at-a-glance capability table → one
section per capability, each with a compiling snippet → runnable example →
**constraints the kernel enforces** table → Development → Versioning and releases →
License. No promo, no sponsor, no ads, no emoji headings, no marketing comparison table.

## Summary

Rewrite the root `README.md` into the `zuraffa_core` shape: accurate v3 architecture,
a runnable first snippet, a Contents TOC, capability sections with real code, a
constraints/gates table, development and release sections — and remove the promo
banner, the sponsor/ad block, the emoji headings and the Freezed marketing table.
This is a chore: no behavior change, no API change, no new dependency.

## Constitution Check

No `.specify/constitution.md` exists; `AGENTS.md` is the authority.

- **§1 as-built architecture is the only contract** — the rewrite *fixes* the README to
  match it (colocated `<library>.zorphy.dart`, plain `build_to: source`, analyzer 14).
  This is the primary driver.
- **§3 version-locked packages** — the install snippet must keep the exact
  `zorphy_annotation: ^3.0.0` / `zorphy: ^3.0.0` line shape that `scripts/publish.sh`
  rewrites with `safe_sed` (lines 232-233). Preserved.
- **§"Clean `dart analyze --fatal-infos`"** — docs-only change; no emitted code.
- `issue_338_analysis_prerequisite_test.dart` pins the `## Repository analysis` heading
  and the `cd zorphy/example` → `dart pub get` → `dart run build_runner build` →
  `dart analyze --fatal-infos` order. That section is preserved verbatim.
- Nothing in the constitution forbids removing marketing content.

## Affected Paths

- `README.md` — the whole file: promo block, sponsor block, emoji headings, stale
  `_br_/` architecture, analyzer claim, Freezed marketing table, footer.
- `.specify/chores/readme-lean-template/{assessment,implement}.md` — workflow records.
- `CHANGELOG.md` — one entry recording the README rewrite (the repo keeps a root
  changelog; a user-visible docs change belongs in it).
- **Out of scope (follow-up)**: `website/docs/migrating-from-freezed.mdx:53` — same
  `_br_/` claim. The docs site's deploy workflow was deleted in `#531`
  (`5ec0dd7 ci: remove Docusaurus website build/deploy workflow from master`), so the
  site is frozen at its last deploy; fixing the source is a separate chore. Recorded
  under Follow-ups.

## Proposed Approach

**Preferred**: Rewrite `README.md` top to bottom in the `zuraffa_core` shape:

1. Title, CI badge (`CI Gate`, `.github/workflows/ci.yaml`), one-paragraph thesis, and a
   short **runnable** `@ZorphyEntity` snippet using the real v3 surface
   (`fromTrusted` / `toWire` / `fromWire`).
2. A "Part of the stack" line pointing at the v3 epic (#175) and the constitution.
3. `---` then **Contents** (anchor TOC).
4. `## Why Zorphy exists` — what the generated surface is and why a zero-preset model.
5. `## Install` — the `^3.0.0` snippet in publish.sh-compatible shape + CLI activation.
6. `## The generated surface at a glance` — a table mapping surface → types → what it
   gives you (mirrors zuraffa_core's "kernel at a glance").
7. One section per capability with a real snippet: archetypes, copyWith/patches, wire
   codecs + `ZorphyBoundaryResult`, descriptor + filters, unions/polymorphism, generics.
8. `## CLI and MCP` — the actual 11 commands and 4 MCP tools.
9. `## Generated files and build output` — the *correct* colocated layout, `.zorphy.dart`
   vs `.g.dart`, `build.yaml` with `source_gen|combining_builder` disabled.
10. `## Repository analysis` — preserved verbatim (test-pinned).
11. `## Migrating v2 → v3` — codemod usage, pointer to root `CHANGELOG.md` for the full
    mapping (as #531 established), and the `zorphy_migrator` freezed path.
12. `## Troubleshooting` — the real causes (stale 2.x `part` lines and `.zorphy.dart`
    files, missing import, generic parameter names, build order).
13. `## Constraints and gates` — table: version sync, analyzer 14, wire-capability
    matrix, module-deletion guard, release gate.
14. `## Development` — per-package commands.
15. `## Versioning and releases` — three version-locked packages, `scripts/publish.sh`,
    two-phase gate.
16. `## License` + `## Acknowledgments` (Morphy lineage, no emoji, no ad).

**Alternatives**:

- *Trim only* — delete the promo/sponsor blocks and fix the `_br_/` claims, leaving the
  rest. Cheaper, but leaves the emoji headings, the Freezed marketing table and the
  missing TOC → doesn't meet "lean and comprehensive in the spirit of zuraffa_core".
- *Rewrite plus fix the website MDX in the same PR* — better end state, but the site has
  no deploy workflow, so the change cannot be observed; it also widens a docs PR beyond
  the repo root. Deferred to a follow-up.

**Paths likely to change**: `README.md`, `CHANGELOG.md`,
`.specify/chores/readme-lean-template/assessment.md`, `.specify/chores/readme-lean-template/implement.md`.

**Verification to run**:

- `cd zorphy && dart test test/release/issue_338_analysis_prerequisite_test.dart` — the
  pinned section survives.
- `cd zorphy && dart test test/release/` — version-sync, release-gate, two-phase-gate and
  fixture-absence tests that copy `README.md` into their fixtures stay green.
- `grep -n "ZURAFFA-LAUNCH-PROMO\|_br_\|Made with\|## Sponsor" README.md` — empty.
- Extract every Dart snippet and confirm its API names exist
  (`fromTrusted`, `toWire`, `fromWire`, `getOrThrow`, `UserPatch.diff`, `apply`).
- `bash scripts/check_version_sync.sh` — unaffected but cheap.
- Confirm the install snippet still matches `safe_sed "s/zorphy_annotation: .*/…/"` in
  the sense that the line it rewrites exists.

## Risks & Considerations

- The README is copied into several release-test fixtures; a malformed file could make
  those tests fail (they only snapshot bytes, so content changes are safe, but a broken
  fence or missing file is not).
- `scripts/publish.sh` rewrites README lines matching `zorphy_annotation: …` and
  `zorphy: …`; if the install snippet changes shape the release rewrite silently no-ops.
  Keep those two lines.
- Marketing/branding removal is a judgment call the owner may want to revisit; the
  sponsor block was live promotional content, and the promo's own validity window ends
  today.
- Deleting `assets/*.png` is **not** part of this chore — the images stay for the sponsor
  relationship even though the README stops linking them (the assessment flags it as a
  follow-up decision).

## Open Questions

None — the objective is concrete and `#497` defines the target.
