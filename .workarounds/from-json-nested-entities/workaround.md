# Workaround: from-json-nested-entities — RETIRED (fix landed, #1385 closed)

> **Status: retired.** The `from-json` nested-entity gap below was fixed in the
> package: `FromJsonCommand` now generates entity files for collected nested
> objects/object-arrays before creating the root, and maps null JSON values to
> `Object?` (never `dynamic?`) — `zorphy/lib/src/cli/commands/entity_commands.dart`.
> `arrrrny/zorphy#1385` is closed (completed) and covered by the regression test
> `zorphy/test/cli/commands/entity_commands_test.dart`. This note is kept as a
> historical record; the workaround itself is removed.

## Original problem (historical)

Reproduced on `zorphy@3.11.6` (`05b36606`):
```text
Created entity: .../fj_out/order/order.dart
.../fj_out/order/order.dart
```
Only `order/order.dart` is written; the imported nested entity files do not exist.

## What
- File: `zorphy/example/test/example_verification_test.dart` (`REQ-16`)
- The example now exercises `from-json` with a NESTED JSON fixture (an object, an object array, and a null) and asserts the generated nested entity files (`review_address/`, `review_item/`) and `Object? get note;` (never `dynamic?`), matching the package regression test. The earlier flat-fixture + `[WORKAROUND #1385]` marker is retired with this note.
- No package `lib/` files were modified by the example PR.

## Issue
- https://github.com/arrrrny/zorphy/issues/1385

## Issue
- https://github.com/arrrrny/zorphy/issues/1385

## Proper Implementation Plan
1. Emit nested entity files for every entry collected in `FromJsonCommand._parseJsonFields` (recursively).
2. Avoid emitting `dynamic?` for `null` JSON values (emit `dynamic` or `Object?`).
3. Update `zorphy/test/cli/commands/entity_commands_test.dart` and add a nested-JSON compile/build check.

## Exit Criteria (met — retired)
- `arrrrny/zorphy#1385` is closed.
- `REQ-16` in `zorphy/example/test/example_verification_test.dart` exercises nested JSON objects/arrays and asserts all referenced entity files exist and compile, with `Object?` (not `dynamic?`) for null.
- This workaround is retired; the historical problem is fixed and covered by the regression test above.
