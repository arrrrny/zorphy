# TDD Cycle Log — 844 (ZRP-W2): generated `ZorphyIntentDescriptor`

Scope: the epic #847 workstream W2, the one workstream no sibling PR covers.
`@ZorphyIntent(replaySafe: …)` is a REQUIRED annotation argument, yet the value
never reached the runtime: a registration site re-decided it by hand and the
durable intent name was `intent.runtimeType.toString()`. This cycle lands the
declared seam — `static const ZorphyIntentDescriptor<I> descriptor` on every
intent node, reporting `intentName` / `replaySafe` / `discriminator` and
delegating `fromWire` to the class's own generated static.

Files touched:

- `zorphy_annotation/lib/src/archetypes.dart` — `@ZorphyIntent(name: …)`.
- `zorphy_annotation/lib/src/zorphy_intent_descriptor.dart` — the interface.
- `zorphy/lib/src/parser/archetype_parser.dart` — reads `name:`.
- `zorphy/lib/src/parser/hierarchy_resolver.dart` — the declared name IS the
  discriminator value, so payload and identity cannot disagree.
- `zorphy/lib/src/emitters/intent_emitter.dart` — the field and the const class.

## Cycle 1 — RED: the annotation has no `name`, the emitter has no descriptor

The runtime test is written first (`zorphy/test/generation/intent_descriptor_test.dart`):
it resolves real fixtures through `HierarchyResolver`, emits them through
`IntentEmitter`, then WRITES THE GENERATED PROGRAM and runs it on the VM, so
every assertion is against executing generated code rather than a string.

```bash
cd zorphy
dart test test/generation/intent_descriptor_test.dart
```

  → loader red: `00:00 +0 -1: Some tests failed` (`No named parameter with the
  name 'name'` — the annotation could not even be constructed)

**RED evidence:**

```text
00:00 +0: loading test/generation/intent_descriptor_test.dart
00:00 +0 -1: loading test/generation/intent_descriptor_test.dart [E]
  Failed to load "test/generation/intent_descriptor_test.dart":
  test/generation/intent_descriptor_test.dart:175:53: Error: No named parameter with the name 'name'.
        const intent = ZorphyIntent(replaySafe: true, name: 'refreshListings');
                                                      ^^^^
  ../zorphy_annotation/lib/src/archetypes.dart:99:9: Context: Found this candidate, but the arguments don't match.
    const ZorphyIntent({
          ^^^^^^^^^^^^
  test/generation/intent_descriptor_test.dart:179:52: Error: The getter 'name' isn't defined for the type 'ZorphyIntent'.
00:00 +0 -1: Some tests failed.
```

## Cycle 2 — RED: the surface compiles, but nothing declares the descriptor

The annotation (and the interface) land first, so the load-time red becomes the
BEHAVIOURAL red the issue is about: the generated intent has no `descriptor`.

```bash
cd zorphy
dart test test/generation/intent_descriptor_test.dart
```

  → behavioural red: `00:37 +3 -5: Some tests failed` (`Member not found:
  'descriptor'` on every generated intent)

**RED evidence:**

```text
00:12 +2 -1: the emitted descriptor every intent node carries a static const descriptor [E]
  main.dart:205:33: Error: Member not found: 'descriptor'.
00:19 +3 -2: the emitted descriptor descriptor.replaySafe and intentName match the class [E]
  main.dart:269:41: Error: Member not found: 'descriptor'.
  main.dart:270:48: Error: Member not found: 'descriptor'.
00:23 +3 -3: the emitted descriptor a leaf keeps its OWN replaySafe decision [E]
00:26 +3 -4: the emitted descriptor the declared name overrides the derived one [E]
00:37 +3 -5: Some tests failed.
```

Five of the nine behaviours are red; the two annotation-side behaviours and the
`runtimeType` structural guard are already green, which is what makes them the
regression pin rather than a tautology.

## Cycle 3 — GREEN: one IR value, two readers

The emitter emits the field and the `final class _<Intent>Descriptor`, both
reading `node.discriminatorValue` / `node.replaySafe` — the same values the
instance getters read, which is what makes `descriptor.replaySafe ==
intent.replaySafe` structural instead of a convention.

```bash
cd zorphy
dart test test/generation/intent_descriptor_test.dart
```

**GREEN evidence:**

```text
00:00 +0: the annotation @ZorphyIntent carries the declared wire name
00:00 +1: the annotation ZorphyIntentDescriptor is the declared seam of an intent
00:00 +2: the emitted descriptor every intent node carries a static const descriptor
00:07 +3: the emitted descriptor the identity surface never reads runtimeType
00:09 +4: the emitted descriptor descriptor.replaySafe and intentName match the class
00:12 +5: the emitted descriptor a leaf keeps its OWN replaySafe decision
00:14 +6: the emitted descriptor the declared name overrides the derived one
00:17 +7: the emitted descriptor descriptor.fromWire and the static fromWire agree
00:19 +8: the emitted descriptor an unknown discriminator on a dispatch root is a BoundaryErr
00:21 +9: (tearDownAll)
00:21 +9: All tests passed!
```

The assertion package's pair (`zorphy_annotation/test/zorphy_intent_descriptor_test.dart`,
AGENTS.md rule 9) is green alongside it:

```bash
cd zorphy_annotation
dart test test/zorphy_intent_descriptor_test.dart
```

```text
00:00 +5: All tests passed!
```

## Neighbouring slices re-run in the same cycle

The intent surface is shared with the digest and composer surfaces, so those
slices are re-run after every edit (the full suite runs once before the push):

```bash
cd zorphy
dart test test/generation/polymorphic_intent_digest_test.dart \
          test/golden/archetype_composer_golden_test.dart \
          test/contract_test
```

```text
00:26 +57: All tests passed!
```

Real code generation is exercised through the two production entry points CI's
`prepare` job uses, so the emitted descriptor is proven against build_runner
output and not only the test harness:

```bash
cd zorphy && dart run build_runner build --build-filter 'test/audit/**'
cd zorphy/example && dart run build_runner build --delete-conflicting-outputs
```

```text
Built with build_runner/aot in 71s; wrote 18 outputs.
Built with build_runner/aot in 91s; wrote 5 outputs.
```

The generated example descriptor, as emitted:

```dart
final class _AddToCartIntentDescriptor
    implements ZorphyIntentDescriptor<AddToCartIntent> {
  const _AddToCartIntentDescriptor._();

  String get intentName {
    return 'add_to_cart_intent';
  }

  bool get replaySafe {
    return true;
  }

  String get discriminator {
    return 'kind';
  }

  ZorphyBoundaryResult<AddToCartIntent> fromWire(Map<String, Object?> raw) {
    return AddToCartIntent.fromWire(raw);
  }
}
```
