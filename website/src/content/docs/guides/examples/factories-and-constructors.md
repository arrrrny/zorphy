---
title: Factories and Constructors
---

This page shows factory constructors and the domain entity factory pattern. See
`zorphy/example/lib/` for runnable archetypes.

In v3 there is no constructor-hiding toggle — a generated class always has
a public constructor, and you add static factories for controlled creation.

## Static factory helpers

```dart
@ZorphyEntity()
abstract class $AssistantMessage implements $ChatMessage {
  @override
  ChatMessageRole get role => ChatMessageRole.assistant;

  static AssistantMessage create({
    required String text,
    DateTime? createdAt,
    List<Attachment>? attachments,
  }) => AssistantMessage(
    text: text,
    attachments: attachments ?? [],
    role: ChatMessageRole.assistant,
    createdAt: createdAt ?? DateTime.now(),
  );
}
```

Static constructors are useful for canned instances, defaults, and convenience
APIs while the generated constructor stays available to the generator.
