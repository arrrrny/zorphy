# TDD Cycle Log — 1385: from-json generates nested entities and emits Object? (not dynamic?) for nulls

Scope: `zorphy/lib/src/cli/commands/entity_commands.dart`
(`FromJsonCommand.run` nested generation + `_parseJsonFields` null inference),
`zorphy/test/cli/commands/entity_commands_test.dart` (regression test + the
line-443 assertion that pinned the old `dynamic?`).

The `from-json` CLI collected nested objects/object-arrays into a `nested`
list in `_parseJsonFields` but never wrote those entity files, so the root
imported missing files; and a null value was built as a nullable `dynamic`,
which `FieldDefinition.fullType` emitted as `dynamic?` (an
`unnecessary_question_mark`). Nested generation and the null inference are the
two behaviors added/changed here.

## Cycle 1 — RED: nested files missing and null emitted as `dynamic?`

`test/cli/commands/entity_commands_test.dart` — "generates nested entity files
and emits dynamic (not dynamic?) for null" runs the issue's exact fixture
(`{"id":"1","address":{"city":"Izmir"},"items":[{"sku":"A1"}],"note":null}`)
with `--name Order` and asserts the three files exist and the root emits a null
field that is NOT `dynamic?`. On the unfixed tree it fails: the nested
`order_address/order_address.dart` / `order_item/order_item.dart` are never
written, and the null is emitted as `dynamic?`.

**RED evidence (commands run, output excerpted):**

- `dart test -j 2 test/cli/commands/entity_commands_test.dart --plain-name "generates nested entity files"`
  on the unfixed tree →
  ```
  00:00 +0 -1: FromJsonCommand generates nested entity files and emits dynamic (not dynamic?) for null [E]
  Expected: true
    Actual: <false>
    order_address/order_address.dart must be generated

  test/cli/commands/entity_commands_test.dart 471:7
  → +0 -1: Some tests failed.
  ```
- Reproducer on the unfixed tree (`from-json` on the order fixture) →
  `find out -type f` lists only `out/order/order.dart`, and that file declares
  `dynamic? get note;` with dangling `../order_address/order_address.dart` and
  `../order_item/order_item.dart` imports.

## Cycle 2 — GREEN: nested files generated, null emitted as `Object?` (never `dynamic?`)

After the fix (`_generateNestedTree` recursion in `run`; null inferred as
`Object?` in `_parseJsonFields`):

- `dart test -j 2 test/cli/commands/entity_commands_test.dart` → `+30: All tests passed!`
  (includes the new regression test and the updated line-443 expectation).
- `dart test -j 2 test/cli/runner_test.dart test/cli/commands/entity_commands_test.dart`
  → `+49: All tests passed!` (from-json path via the CLI runner).
- Generated order fixture now writes `order/order.dart`,
  `order_address/order_address.dart`, `order_item/order_item.dart`; the root
  declares `Object? get note;` (not `dynamic?`) and the nested files exist.
- Acceptance 3 (scratch package, zorphy SDK `>=3.13.0`):
  `dart run build_runner build` writes the three `.zorphy.dart` parts and
  `dart analyze --fatal-infos` → `No issues found!` (exit 0).

**Note on the null type**: the inference is `Object?` (an inference the issue
explicitly allows — "dynamic (or Object?)") rather than non-nullable `dynamic`,
because the build_runner builder re-emits a `dynamic` field as `dynamic?` in
the generated part (verified: entity `dynamic get note;` → part
`dynamic? _note` / `dynamic? note`, an `unnecessary_question_mark`). `Object?`
stays clean through the builder. Fixing the builder emitter is outside the
brief's named blast radius (`entity_commands.dart`, `FieldDefinition.fullType`,
`_inferType`, the test) and is not done here; the latent builder
`dynamic`->`dynamic?` behavior is recorded as a separate out-of-scope note.

## Changed paths and pairing

- `zorphy/lib/src/cli/commands/entity_commands.dart` (paired with
  `zorphy/test/cli/commands/entity_commands_test.dart`, updated in this PR).
- `zorphy/test/cli/commands/entity_commands_test.dart` (adds the regression
  test; updates the line-443 assertion that pinned the old `dynamic?`).
- `specs/1385-from-json-nested-entities/tdd/cycle-log.md` (this file; added in
  the same PR as the `zorphy/lib/**` change, per the TDD artifact gate).
