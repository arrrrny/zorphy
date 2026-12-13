# TDD Cycle Log — 1085: boundary codec review follow-up

Scope: the two Minor findings the review of `arrrrny/zorphy#1082` left
unowned, plus the paired-test and stale-comment chores the same review named.

Files:
- `zorphy/lib/src/emission/boundary_codec_emitter.dart`
- `zorphy/test/emission/boundary_codec_emitter_test.dart`
- `zorphy/lib/src/emission/archetype_composer.dart` (comments only)
- `zorphy/test/emission/archetype_composer_test.dart`
- `zorphy/test/release/wire_capability_matrix_test.dart`

## Cycle 1 — RED: a `Set<T>` element ignores the caller's encoder

The `Set` element encode forwarded `encoderNames` but not `encoders`, so
`_encodeTypeParameter` took its `hasEncoder == false` path: a type-parameter
element encoded through the runtime guard while the same `T` in a `List<T>`
used the caller's `encodeT`.

```bash
cd zorphy
dart test -j 2 test/emission/boundary_codec_emitter_test.dart \
  -n "Set<T> encodes through encodeT"
```

**RED evidence:**

  → `00:08 +0 -1: Some tests failed.`

```text
00:08 +0 -1: #1085 review — a Set<T> element honors the caller's encoder Set<T> encodes through encodeT exactly as List<T> does [E]
  Expected: '{n: 101},{n: 102}'
    Actual: '1,2'
     Which: is different.
            Expected: {n: 101},{ ...
              Actual: 1,2
                      ^
             Differ at offset 0

Failing tests:
  test/emission/boundary_codec_emitter_test.dart: #1085 review — a Set<T> element honors the caller's encoder Set<T> encodes through encodeT exactly as List<T> does
```

## Cycle 2 — GREEN: forward the encoder to the Set element

Fix: pass `encoders: encoders` beside `encoderNames: encoderNames` in the
`_Shape.set` branch of `_wireExpression`. The set comparator is `null` for a
type-parameter element (`_setSortComparator`), so no sort ever sees the
encoded value.

```bash
cd zorphy
dart test -j 2 test/emission/boundary_codec_emitter_test.dart \
  -n "Set<T> encodes through encodeT"
```

  → `00:07 +1: All tests passed!`

## Characterization (green on the base tree, pins today's contract)

- `Narrow held as Measure<num> encodes a tag fromWire rejects` pins the
  withheld-arm round trip: the encode side has no error arm and returns the
  runtime-type map, and `Measure.fromWire` rejects that tag. The `_canNameAt`
  doc now states the decode/encode asymmetry this test asserts.
- `a generic dispatch child and its generic leaf both decode` pins the
  #1060 `_walkCodec` contract that the refreshed composer comments describe.

## Matrix slice

```bash
cd zorphy
dart test -j 2 test/release/wire_capability_matrix_test.dart
```

  → `00:15 +13: All tests passed!`

The `Set<T>` boundary row now exercises a type-parameter element through
`Box<T>` and asserts it encodes through `encodeT`.

## Paired-test slice

```bash
cd zorphy
dart test -j 2 test/emission/boundary_codec_emitter_test.dart \
  test/emission/archetype_composer_test.dart
```

  → `00:23 +16: All tests passed!`
