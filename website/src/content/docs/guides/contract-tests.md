---
title: Generated Contract Tests
---

The `zorphy_contract_test` builder emits a real test file beside every
archetype library: `test/contracts/<library>_zorphy_contract_test.dart`. It is
opt-in (`auto_apply: none`), so nothing enters your test suite unless you ask
for it.

```yaml
# build.yaml in the consuming package
targets:
  $default:
    builders:
      zorphy:zorphy_contract_test:
        enabled: true
        options:
          type_overrides:
            CompositeAbortFailure.failures: AppFailure
```

The builder asserts against the generated classes, so the `.zorphy.dart` part
must exist first (`applies_builders: [zorphy:zorphy]`).

## What the generated suite pins

For every archetype in the library:

- structural equality and `hashCode`;
- `copyWith` isolation, including clearing a nullable field;
- `toWire` / `fromWire` round-trips;
- `BoundaryErr` paths for malformed payloads;
- every `resolvePath` JSON pointer the descriptor exposes.

These are exactly the rows the mutation gate's surviving mutants live on the
wrong side of, so the generated suite is a mutation-ready oracle: extend it,
never weaken it.

## `type_overrides`

A field whose type the build cannot resolve (for example `List<AppFailure>`
while `AppFailure`'s own part is still being built) is declared here instead of
being scraped from the source. Keys are `<ConcreteClassName>.<field>` or a bare
field name; a `fieldItem` / `fieldKey` / `fieldValue` element inherits its
field's entry.

Unsupported options fail the build with an `ArgumentError` naming them.
