---
title: Redacting Sensitive Fields
---

`@ZorphyRedacted()` keeps a field out of `toString()` output. A bearer secret
— a cookie value, a token, a password — would otherwise reach a log line or a
crash report through the generated string representation.

```dart
@ZorphyValue()
abstract class $CookieRecord {
  String get name;

  @ZorphyRedacted()
  String get value; // a cookie's bearer secret
}
```

The generated `toString()` prints `<redacted>` for that field:

```text
CookieRecord(name: session, value: <redacted>)
```

## What it does not change

The annotation affects `toString()` ONLY. The field keeps:

- its wire form (`toWire` writes it, `fromWire` reads it),
- its equality and `hashCode`,
- its `copyWith` / `copyWithField` behavior,
- its patch semantics and `changedPaths`.

That split is deliberate: redaction is a display concern, and changing the
wire contract (or the field's type) to hide a value would break persistence and
sync for everyone.

## Related

- `@ZorphyField(ignore: true)` removes a field from the wire surface instead,
  while keeping it as a constructor field and patch member.
- `@ZorphyDomainBool()` exempts a genuine domain boolean from the
  `ZORPHY_LINT_NO_BOOL_FLAGS` diagnostic.
