---
title: Cross-Library Inheritance
---

A hierarchy can span libraries: a root declared in one library, concrete leaves
in another. The generator resolves the cross-library closure so the leaf emits a
complete surface that type-checks against the base, without a mirror tree or a
manual import list.

```dart
// lib/orders/order.dart  (library A — the root)
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Order {
  String get id;
}
```

```dart
// lib/billing/order-invoice.dart  (library B — a leaf)
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'package:app/orders/order.dart';

@ZorphyEntity()
abstract class $OrderInvoice implements $Order {
  String get invoiceNumber;
}
```

## How the closure resolves

When a library emits a leaf whose base lives elsewhere, the emitting library
still sees the base in its resolved node set: the base participates in the
field merge and the `extends` edge, but the base's OWN top-level surfaces
(`<Base>Fields`, `<Base>Lenses`, the base descriptor) are emitted once, in the
base's library — not repeated into the leaf's part. That keeps each library's
part self-contained and avoids duplicate declarations.

## Rules

- The leaf is emitted from its own library; the base stays available for the
  merge and the subtyping edge.
- A cross-library leaf's patch extends the root patch (or the nearest patch
  base), so it is a `ZorphyPatch<Root>` and not a `ZorphyPatch<Leaf>` — a leaf
  descriptor cannot return one.
- Generic leaves are still emitted, but their patch surface is fail-closed (a
  generic entity has no compilable patch surface with `T` as a raw type).

## Build setup

Each library declares its own `part '<library>.zorphy.dart';` and runs the
builder over its own annotated libraries. Cross-library references are plain
imports — the builder does not need to know the boundary at configuration time.