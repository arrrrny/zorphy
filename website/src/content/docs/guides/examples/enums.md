---
title: Enums
---

Zorphy keeps enums as first-class fields. See `zorphy/example/lib/` for
runnable archetypes.

```dart
enum Status { active, inactive, pending, suspended }

@ZorphyEntity(principalKey: #id)
abstract class $Task {
  String get id;
  String get title;
  Status get status;
}
```

## Why it matters

- Enums serialize cleanly with the wire codecs (`toWire` writes the enum NAME).
- Pattern matching stays expressive.
- Generated helpers still work the same.

```dart
final task = Task(
  id: 'task-001',
  title: 'Complete docs',
  status: Status.active,
);
```
