---
title: "@ZorphyDomainBool"
---

`@ZorphyDomainBool()` marks a boolean field or getter as a genuine domain
boolean. It exempts the member from the `ZORPHY_LINT_NO_BOOL_FLAGS` lint, which
otherwise flags booleans whose names read as flags (`isActive`, `hasError`)
rather than domain values.

Apply it to the member — on an abstract getter or on a real field:

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Account {
  String get id;

  @ZorphyDomainBool()
  bool get isVerified; // an abstract getter — annotated on the getter

  @ZorphyDomainBool()
  final bool hasOAuth; // a real field — annotated on the field
}
```

## Getter vs field

- **Abstract getter** — annotate the getter (`bool get isVerified;` with the
  annotation above it).
- **Real field** — annotate the field (`@ZorphyDomainBool() final bool hasOAuth;`).

The annotation is a lint-suppression/semantic marker only: it does not change
the wire form (`toWire` writes it, `fromWire` reads it), the equality or
`hashCode`, or the field's patch semantics. It tells the generator (and the
linter) "this boolean is a domain value, not a flag to be renamed".

## What it does not do

It does not change the field's type, its name on the wire, or its patch
semantics — those are governed by the surrounding archetype. It only settles the
boolean-flag lint question for the annotated member.