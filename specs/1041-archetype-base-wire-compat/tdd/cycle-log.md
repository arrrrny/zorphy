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

## Cycle 3 (#1059) — RED: the intent marker still carries `intentDigest()`

The same 3.7.0 break was still live for the intent family: `ZorphyIntentBase`
declared `String intentDigest();` (added with `toWire` in #1028), and the 3.6.0
emitter emitted neither member. A pre-3.7.0 intent part was therefore still
abstract-by-missing-member. The compat fixture now carries the 3.6.x intent
shape (no digest member at all), which is the compile-time gate.

**RED evidence**

- `cd zorphy_annotation && dart test -j 2 test/legacy_part_compat_test.dart`
  → `00:00 +0 -1: Some tests failed.`
  - `final class LegacyIntent implements ZorphyIntentBase {`
  - `lib/src/archetype_bases.dart:33:10: Context: 'ZorphyIntentBase.intentDigest' is defined here.`

And the base-typed wire call misreported a 3.7.0-generated part as older:

- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart`
  → `00:00 +6 -1: Some tests failed.`
  - `Unsupported operation: _WireFrom370 was generated before zorphy 3.7.0 and has no wire form; regenerate its .zorphy.dart part.`
  - `package:zorphy_annotation/src/archetype_bases.dart 139:5  ZorphyPolymorphicWire.toWire`

## Cycle 4 (#1059) — GREEN: the digest is opt-in; 3.7.0 output keeps dispatch

`ZorphyIntentBase` is memberless again. The digest is the opt-in
`ZorphyIntentDigestible` capability (generated intents declare it), and the
`ZorphyIntentDigestCall` extension keeps the base-typed call. Both extensions
now fall back to the part's own instance method for 3.7.0 output (the marker
carried it then), and only a genuinely older part gets the named
`UnsupportedError`. The emitter test expectations normalize whitespace so the
assertion pins the declaration, not the formatter's wrapping.

```bash
cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart test/legacy_part_compat_test.dart test/annotations_test.dart test/zorphy_intent_descriptor_test.dart
```

```text
00:00 +25: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/emission/intent_emitter_test.dart test/emitters/intent_emitter_test.dart test/runtime/intent_emitter_evaluated_test.dart
```

```text
00:45 +20: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/archetypes/archetypes_test.dart test/generation/polymorphic_intent_digest_test.dart test/runtime/patch_base_evaluated_test.dart
```

```text
00:20 +61: All tests passed!
```

```bash
bash scripts/check_lockstep_consumer.sh
```

```text
== compiling the fresh consumer
OK: a fresh consumer resolves and compiles against zorphy_annotation
```

```bash
cd zorphy && bash tool/api_summary_regenerate.sh --check
```

exit 0.
