# Workaround: from-json-nested-entities

## Why
The `zorphy from-json` CLI command (`zorphy/lib/src/cli/commands/entity_commands.dart`) collects nested objects and object arrays in `nested`, never writes those entity files, yet emits `import '../order_address/order_address.dart';` / `import '../order_item/order_item.dart';` and `$OrderAddress` / `List<$OrderItem>` getters — plus `dynamic?` for `null` JSON fields.

Reproduced on `zorphy@3.11.6` (`05b36606`):
```text
Created entity: .../fj_out/order/order.dart
.../fj_out/order/order.dart
```
Only `order/order.dart` is written; the imported nested entity files do not exist.

## What
- File: `zorphy/example/test/example_verification_test.dart` (`REQ-16`)
- Exercises `from-json` with a flat JSON fixture (`review.json`) so the subprocess lifecycle verifies without generating uncompilable dangling imports; logs `[WORKAROUND arrrrny/zorphy#1385]` for nested JSON objects/arrays and `dynamic?`.
- No package `lib/` files were modified.

## Issue
- https://github.com/arrrrny/zorphy/issues/1385

## Proper Implementation Plan
1. Emit nested entity files for every entry collected in `FromJsonCommand._parseJsonFields` (recursively).
2. Avoid emitting `dynamic?` for `null` JSON values (emit `dynamic` or `Object?`).
3. Update `zorphy/test/cli/commands/entity_commands_test.dart` and add a nested-JSON compile/build check.

## Exit Criteria
- `arrrrny/zorphy#1385` is closed.
- `REQ-16` in `zorphy/example/test/example_verification_test.dart` exercises nested JSON objects/arrays and asserts all referenced entity files exist and compile.
- This workaround directory and inline marker are removed via `/skill:workaround-whole from-json-nested-entities`.
