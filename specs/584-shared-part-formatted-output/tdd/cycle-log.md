# TDD Cycle Log — 584 (PR #585): the shared-part builder writes formatted Dart

Scope: `zorphy/lib/src/shared_part_builder.dart` (`zorphySharedPartBuilder`).
The builder assembles `// dart format width=80` + `part of '…';` + the lint
header + the composer's fragment and writes it as a plain `build_to: source`
part. The composer joins its individually-formatted fragments with a blank line
and the `part of` header adds another, so the raw assembly carried two blank
lines between top-level declarations and over-long literals the formatter would
wrap — a pure regeneration then showed a non-empty git diff until the consumer
remembered `dart format` (the diff issue #584 measured). The fix formats the
fully-assembled source once at the write boundary (resolving the consumer's
language version from its package config, #585) so the emitted part is a fixed
point of `DartFormatter` and regeneration is a byte-clean no-op.

## Cycle 1 — RED: new write-boundary formatter test against the unfixed builder

The new `test/emission/shared_part_builder_format_test.dart` drives the REAL
builder (`zorphySharedPartBuilder`) over a fixture `$Shape` library with a long
string field, captures what it writes, and asserts the emitted source is a fixed
point of `DartFormatter` (formatting it again changes nothing). Run against the
base (unfixed) builder (the `zorphy/lib` tree reverted to `origin/master`), the
behavior test fails: the emitted part still carries the double blank line the
formatter collapses.

**RED evidence (command run, output excerpted):**

```bash
dart test test/emission/shared_part_builder_format_test.dart
```

  → `00:07 +0 -1: Some tests failed.` against the base (unfixed) builder;
  excerpt:

```text
     Which: is different.
           Expected: ...   }
}


class Sh ...
           Actual: ...   }
}

class Shap ...
                             ^
            Differ at offset 4742
  builder output is not formatted — a regeneration would show a non-empty git diff until `dart format` runs (#584)

  test/emission/shared_part_builder_format_test.dart 77:7  main.<fn>.<fn>

00:07 +0 -1: Some tests failed.

Failing tests:
  test/emission/shared_part_builder_format_test.dart: shared-part builder writes formatted Dart (#584) emitted source is a fixed point of DartFormatter
```

## Cycle 1 — GREEN: format the assembled source at the write boundary

`shared_part_builder.dart` now formats the assembled source once via `_format`
(resolving the consumer's `languageVersion` from `buildStep.packageConfig`,
falling back to `DartFormatter.latestLanguageVersion` only when the lookup
fails) and pins `// dart format width=80` in the emitted header so the two
formatter passes — this one and the consumer's own `dart format` — agree
regardless of consumer config.

**GREEN evidence (command run, output):**

```bash
dart test test/emission/shared_part_builder_format_test.dart
```

  → `00:07 +1: All tests passed!`