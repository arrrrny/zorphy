# TDD Cycle Log — 1041: the archetype base surface admits previous-minor parts

Scope: `zorphy_annotation/lib/src/archetype_bases.dart` plus the emitters that
declare the wire capability on generated parts
(`zorphy/lib/src/emission/polymorphic_class_emitter.dart`,
`zorphy/lib/src/emission/intent_emitter.dart`,
`zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/lib/src/emission/archetype_composer.dart`).

## Cycle 1 — RED: a pre-3.7.0 generated part no longer compiles

`3.7.0` declared `toWire({int depth, int maxDepth})` on
`ZorphyPolymorphicBase` (which also became a `ZorphyWireEncodable`), so a part
generated before it is abstract-by-missing-member. The reproduction is a test
file carrying the previous minor's own output shape: a union root and variant
with no wire member (the measured `AsyncSliceIdle` shape), a state slice, a
value with the legacy bounded `toWire`, and an intent with `intentDigest`. The
release-gate consumer carries the same shapes.

**RED evidence**

- `cd zorphy_annotation && dart test -j 2 test/legacy_part_compat_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `test/legacy_part_compat_test.dart:26:13: Error: The non-abstract class 'LegacyStateIdle' is missing implementations for these members:`
  - ` - ZorphyPolymorphicBase.toWire`
  - ` - ZorphyWireEncodable.toWire`
  - `lib/src/archetype_bases.dart:89:24: Context: 'ZorphyPolymorphicBase.toWire' is defined here.`
- `DART=/usr/local/share/flutter/bin/dart bash scripts/check_lockstep_consumer.sh`
  → `== compiling the fresh consumer` … exit 254
  - `bin/main.dart:29:13: Error: The non-abstract class 'LegacySliceIdle' is missing implementations for these members:`
  - ` - ZorphyPolymorphicBase.toWire`
  - ` - ZorphyWireEncodable.toWire`
  - `bin/main.dart:34:13: Error: The non-abstract class 'LegacyStateIdle' is missing implementations for these members:`
  - ` - ZorphyPolymorphicBase.toWire`
  - ` - ZorphyWireEncodable.toWire`

## Cycle 2 — GREEN: the family markers are memberless; the capability is opt-in

`ZorphyPolymorphicBase` (and every family marker) is a pure marker again.
`ZorphyBoundedWireEncodable` carries the bounded signature, generated parts
declare it, and the `ZorphyPolymorphicWire` extension keeps the base-typed
call (forwarding `depth`/`maxDepth` to the part's own encoder).

```bash
cd zorphy_annotation && dart test -j 2 test/legacy_part_compat_test.dart test/archetype_bases_test.dart
```

```text
00:00 +7: All tests passed!
```

```bash
DART=/usr/local/share/flutter/bin/dart bash scripts/check_lockstep_consumer.sh
```

```text
== compiling the fresh consumer
OK: a fresh consumer resolves and compiles against zorphy_annotation
```

exit 0.
