# Spec — 1273: identity-field scoping / digest exclusion on `@ZorphyIntent`

Issue: arrrrny/zorphy#1273 (P0 — blocks `arrrrny/dart_web_scraper#624`, `#625`).
This file records the assessment; the issue body is the authoritative contract.

## Problem

1. `zorphy/lib/src/emission/intent_emitter/payload_helpers.dart` (`_digestEntries`)
   hashed EVERY non-ignored field of a `@ZorphyIntent` into `intentDigest()`.
2. `@ZorphyField(ignore: true)` drops a field from BOTH `toWire()`/`fromWire()`
   AND `intentDigest()` — so an ephemeral field cannot survive a crash-recovery
   checkpoint while staying out of the durable identity.
3. `@ZorphyRedacted()` only masks `toString()`: the secret was STILL hashed into
   `intentDigest()`.
4. A durable intent such as `$ScrapePageIntent(target, refreshKey, requestSlots)`
   needs `requestSlots` on the wire (recovery) but out of the digest, so
   `intent.intentDigest()` can match `@ZfaDurableTask(identity: [#target, #refreshKey])`.

## Remediation (as implemented)

- `@ZorphyField(includeInDigest: false)` (default `true`): the field keeps its
  complete `toWire()`/`fromWire()` form and leaves only `intentDigest()`.
  Read into `ZorphyFieldIr.includeInDigest`.
- `@ZorphyIntent(identity: [#target, #refreshKey])`: an allowlist for the
  digest, inherited whole down the intent hierarchy like `principalKey`
  (`ZorphyNodeIr.identityFields`). Empty/absent means "no declared identity".
- One predicate, `ZorphyNodeIr.digests(field)`, is shared by the emitter and
  the resolver: it drops ignored fields, `includeInDigest: false` fields, and
  fields outside a declared identity.
- Generation-time diagnostics: `ZORPHY_E009` when an identity entry names no
  visible payload field, an ignored one, or one already excluded by
  `includeInDigest: false`; `ZORPHY_E010` when a `@ZorphyRedacted()` field
  would still enter the digest.

## Acceptance criteria (1:1 with the issue checklist)

- [ ] Two `@ZorphyIntent` instances with identical identity fields and
      different `includeInDigest: false` fields produce identical
      `intentDigest()` while both round-tripping all fields through
      `toWire()`/`fromWire()`.
- [ ] Invalid `identity` symbol on `@ZorphyIntent` emits a compile-time
      `ZorphyDiagnostic`.
- [ ] `dart analyze --fatal-infos` and `dart test -j 2` green.

Evidence per item: `tdd/cycle-log.md` and the PR body.
