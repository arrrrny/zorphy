# #1269 — no raw `print()` left in `zorphy/lib`: codegen diagnostics through `package:logging`, CLI output through an injectable sink

The polymorphic emitter and the archetype parser reported skipped/dropped
constructors with `print(...)`; `SelfUpdateCommand` was the last CLI command
still writing straight to stdout instead of an injectable `StringSink` (the
`#1228` migration missed it). This cycle routes the generator diagnostics
through `package:logging` and the command output through `output`.

## Cycle 1 — logging + injectable sink

**RED evidence (commands run, outputs excerpted):**

- The CLI test against the pre-fix `SelfUpdateCommand` (no `output` parameter
  to inject, no `out` field):

  ```bash
  cd zorphy && dart test -j 2 test/cli/commands/update_commands_test.dart
  ```

  ```text
  +0 -1: loading test/cli/commands/update_commands_test.dart [E]
    Failed to load "test/cli/commands/update_commands_test.dart":
    test/cli/commands/update_commands_test.dart:16:62: Error: No named parameter with the name 'output'.
    test/cli/commands/update_commands_test.dart:35:32: Error: The getter 'out' isn't defined for the type 'SelfUpdateCommand'.
  → +0 -1: Some tests failed.
  ```

- The emitter skip warning against the pre-fix `print(...)`:

  ```bash
  cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter/class_named_constructors_test.dart
  ```

  ```text
  +2 -1: a skipped named constructor is reported on the emission logger [E]
    Expected: an object with length of <1>
      Actual: []
       Which: has length of <0>
  → +13 -1: Some tests failed.
  ```

- The parser diagnostic capture against the pre-fix `print(...)`:

  ```bash
  cd zorphy && dart test -j 2 test/runtime/archetype_parser_evaluated_test.dart --name 'logs the unnamed redirect|names an unnamed root|does not log when the dropped redirect'
  ```

  ```text
  +0 -1: union parser defensive branches logs the unnamed redirect it drops, naming root and target [E]
    Expected: an object with length of <1>
      Actual: []
       Which: has length of <0>
  +0 -2: union parser defensive branches names an unnamed root as the literal $ in the diagnostic [E]
    Expected: an object with length of <1>
      Actual: []
       Which: has length of <0>
  → +1 -2: Some tests failed.
  ```

**GREEN step.** The emitter and the parser warn through a `Logger`
(`zorphy.emission` / `zorphy.parser`) instead of printing;
`SelfUpdateCommand` takes `StringSink? output` (stdout by default), writes
every line with `out.writeln`, and `buildZorphyRunner` forwards its own
`output` to it. `logging` is declared as a direct dependency (it already
resolved transitively) and the dependency-pin guard records it.

**GREEN evidence.**

```bash
cd zorphy && dart test -j 2 test/cli/commands/update_commands_test.dart \
  test/emission/polymorphic_class_emitter/class_named_constructors_test.dart \
  test/release/dependency_constraints_unchanged_test.dart
```

```text
+24: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/runtime/archetype_parser_evaluated_test.dart \
  --name 'logs the unnamed redirect|names an unnamed root|does not log when the dropped redirect'
```

```text
+3: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/emission/union_root_factories_and_statics_test.dart \
  --name 'a factory name that collides|an unnamed body factory does not collide'
```

```text
+2: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/cli test/emission/polymorphic_class_emitter \
  test/parser test/api/api_summary_golden_test.dart \
  test/mutation_scope_inventory_test.dart \
  test/runtime/archetype_parser_evaluated_test.dart
```

```text
+615: All tests passed!
```

The first full-suite run (`cd zorphy && dart test -j 2`) reached 3698 tests with
a single failure: this new spec directory had no `tdd/test-list.md`
(`specs/*/ without tdd/test-list.md: 1269-print-cleanup`). The test list was
added and its slice re-run:

```bash
cd zorphy && dart test -j 2 test/release/tdd_backfill_completeness_test.dart
```

```text
+4: All tests passed!
```

A second full run after the test list landed:

```bash
cd zorphy && dart test -j 2
```

```text
+3699: All tests passed!
```

## Cycle 2 — review fix: route the loggers into the build log

The #1276 review found the new loggers unreachable in a real build: with
hierarchical logging off, a non-root logger publishes to `Logger.root`, and
build_runner only listens on its own `log` zone logger. The builder now
subscribes to `Logger.root.onRecord` for the duration of one build step,
forwards zorphy's records to `log`, and cancels in `finally`.

**RED evidence (commands run, outputs excerpted):**

- The mirrored builder test, with the bridge absent (the build succeeds, the
  record simply never reaches the build logger):

  ```bash
  cd zorphy && dart test -j 2 test/shared_part_builder_test.dart \
    --name 'a parser warning is forwarded to the build log'
  ```

  ```text
  +0 -1: generator diagnostics reach the build log a parser warning is forwarded to the build log [E]
    Expected: non-empty
      Actual: []

    package:matcher                           expect
    test/shared_part_builder_test.dart 168:7  main.<fn>.<fn>

  +0 -1: Some tests failed.
  ```

**GREEN step.** `_ZorphySharedPartBuilder.build` bridges `Logger.root.onRecord`
(filtered to `zorphy.*`) to package:build's `log` for one build step. The
`_run` helper in `update_commands_test.dart` takes the `VersionChecker` it
actually reuses instead of a whole `SelfUpdateCommand` it then discarded.

**GREEN evidence.**

```bash
cd zorphy && dart test -j 2 test/shared_part_builder_test.dart \
  test/parser/shared_part_builder_cache_test.dart \
  test/emission/shared_part_builder_format_test.dart
```

```text
+32: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/cli/commands/update_commands_test.dart
```

```text
+9: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter/class_named_constructors_test.dart
```

```text
+14: All tests passed!
```

```bash
cd zorphy && dart test -j 2 test/runtime/archetype_parser_evaluated_test.dart \
  --name 'unnamed redirect|unnamed root|does not log when the dropped redirect'
```

```text
+3: All tests passed!
```
