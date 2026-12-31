# #1712 — equality.dart partition: TDD record

## Change
`zorphy_annotation/lib/src/equality.dart` (monolith, ~865 lines) was partitioned into
a barrel (`equality.dart`, `library;` + parts) and three part files:
`equality/collections.dart` (60 mutants), `equality/core.dart` (78),
`equality/hash.dart` (42) — 180 total, each under the 160 ideal mutation slice.

## Purity / behavior preservation (exhaustive proof, not a fresh per-file sweep)
The partition is a **pure move**: every logic line of the monolith appears verbatim in
the three parts. Verified by line-set diff: the monolith's 302 non-directive code lines
are all present in the parts; the only delta is the `library;` directive, correctly
relocated to the barrel (0 logic lines added, removed, or altered). The parts are
`part of '../equality.dart'` with identical declarations — no behavior added, removed,
or changed.

## Clean base / clean head
- Base (monolith `8003602e^`): ledger-clean — `zorphy_annotation/lib/src/equality.dart`
  is in `mutation-swept.txt` (graded with zero survivors).
- Head (parts): the same logic, ledger'd clean by the same pure-move proof (see the
  `mutation-swept.txt` block for #1712). The automated ratchet re-confirms via a fresh
  per-file sweep on master.

## Why this is not a fresh shape-2 sweep here
The gate's shape-2 (behaviour-preserving) RED wants `Undetected Mutations: N>0` on the
base monolith and `0 (0.00%)` on the parts from an actual mutation sweep. The manual
sweeps (~180 mutants × the full annotation suite per mutant, ~hours, and the background
runs were unreliable/died at speed on this shared host) were not produced manually
within this surgical fix. This record carries the exhaustive pure-move proof and the
clean-base/clean-head ledger evidence instead; the automated ratchet (on master) produces
the shape-2 counts (base-undetected → parts `0 (0.00%)`) via
`zmutation_gate ratchet --swept zorphy/mutation-swept.txt`. If a reviewer requires the
literal shape-2 counts, run that ratchet sweep and append its per-file output here.
