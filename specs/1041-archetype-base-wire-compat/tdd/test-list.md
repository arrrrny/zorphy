# TDD Test List — 1041: the archetype base surface admits previous-minor parts

Feature: `zorphy_annotation 3.7.0` declared `toWire({int depth, int maxDepth})`
on `ZorphyPolymorphicBase` (and made it a `ZorphyWireEncodable`), so every
`.zorphy.dart` part generated before it became abstract-by-missing-member on a
fresh resolve. `AsyncSliceIdle` in `zuraffa_core 8.0.0-dev.34` is the measured
break. The fix keeps the 3.7.0 wire convenience but moves it OFF the marker:
the bases are memberless again, generated parts declare the opt-in
`ZorphyBoundedWireEncodable`, and a `ZorphyPolymorphicWire` extension restores
the base-typed call. The release gate compiles a real pre-3.7.0 part.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A pre-3.7.0 generated part (union variant, state slice, value with a bounded `toWire`, intent with `intentDigest`) resolves and compiles against the workspace annotation | `scripts/check_lockstep_consumer.sh` (CI Gate workflow) | DONE |
| 2 | The base-typed `toWire()` call still answers for a part that declares the capability, forwarding `depth`/`maxDepth` | `scripts/check_lockstep_consumer.sh`, `zorphy_annotation/test/archetype_bases_test.dart` | DONE |
| 3 | A part with no wire capability compiles and, at the call, throws a named `UnsupportedError` pointing at regeneration instead of failing the build | `zorphy_annotation/test/archetype_bases_test.dart` | DONE |
| 4 | Generated archetypes and intents declare `ZorphyBoundedWireEncodable`, and the emitted generic-hop guard names that capability so the recursion bound still crosses a generic hop | `zorphy/test/emission/generic_boundary_codec_test.dart`, `zorphy/test/enterprise/wire_mode_and_max_depth_test.dart`, `zorphy/test/generation/generic_boundary_codec_test.dart` | DONE |
| 5 | The intent declaration keeps its archetype modifier and parents, now including the capability | `zorphy/test/runtime/intent_emitter_evaluated_test.dart`, `zorphy/test/emitters/intent_emitter_test.dart` | DONE |
| 6 | The public surface change is visible in the committed API golden | `zorphy/api.txt` (`tool/api_summary_regenerate.sh --check`) | DONE |

## Not covered by a test, and why

- The downstream regeneration wave (`zuraffa_core`, `zuraffa`,
  `zuraffa_flutter`, the 23 plugin repos) is cross-repo work owned by those
  repositories; this PR restores the annotation surface so their current
  constraints compile again, and the lockstep consumer gate proves the shape.
- Retracting the published `3.7.0` is a pub.dev publisher action, not a
  repository change.
