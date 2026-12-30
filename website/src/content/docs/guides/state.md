---
title: "@ZorphyState"
---

A `@ZorphyState` is the root of a sealed state hierarchy — a set of concrete
state nodes the generator infers from the same-library declarations (or you
list explicitly). It is the state-machine counterpart of `@ZorphyEntity`:
identity lives on the state nodes, and the root carries the subtype discriminator
used on the wire.

```dart
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyState()
abstract class $OrderState {
  String get orderId;
}

@ZorphyEntity()
abstract class $Pending implements $OrderState {
  DateTime get placedAt;
}

@ZorphyEntity()
abstract class $Shipped implements $OrderState {
  DateTime get shippedAt;
}
```

The generator emits the sealed `OrderState` root plus one concrete patch per
state node (state hierarchies DO get patch surfaces — unlike value/union/intent
archetypes), so a partial update of any node type-checks against its own state.

## explicitSubTypes

By default the generator infers subtypes from same-library declarations. When a
subtype lives in another library (or the inference is ambiguous), list it:

```dart
@ZorphyState(explicitSubTypes: [$FileAttachment, $LinkAttachment])
abstract class $Attachment {
  String get name;
}

@ZorphyEntity()
abstract class $FileAttachment implements $Attachment {
  String get fileName;
  String get url;
}

@ZorphyEntity()
abstract class $LinkAttachment implements $Attachment {
  String get url;
}
```

`explicitSubTypes` takes the generated concrete types; use them when the
same-library inference cannot see the subtype.

## discriminator

The wire field carrying the subtype tag defaults to `kind`. Override it when an
existing payload already uses a different tag name — the discriminator is the
contract on the wire, so changing it breaks stored payloads.

## Patches

A bare `@ZorphyState` root gets a `<Name>Patch` exactly like an entity root,
and each concrete state node its own patch (leaf patches extend the root
patch). `@ZorphyValue`, `@ZorphyUnion` and `@ZorphyIntent` roots get no patch
class. A changed nested object inside a state
node is a whole-value `PatchValue.set`, not a leaf sub-patch — the same rule as
entities.

## Not a value or a union

`ZorphyState` is neither `@ZorphyValue` (no identity semantics) nor
`@ZorphyUnion` (a closed set of siblings with redirecting factories). It models
a hierarchy of state nodes that share a base and are distinguished by a
discriminator.