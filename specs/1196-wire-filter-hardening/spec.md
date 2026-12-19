# 1196 — Harden the query predicate wire decoder

Issue: https://github.com/arrrrny/zorphy/issues/1196
Package: `zorphy_annotation`

## Summary

`ZorphyFilter.fromWire` decoded untrusted wire input with unchecked casts,
recursed without a bound, and exposed `dynamic` in its public wire API. This
feature makes the decoder total over malformed input:

1. Every wire field is validated explicitly before use: a non-`String` `op`
   or `field`, a non-map child entry, or a map with non-`String` keys throws
   `FormatException`, never a raw `TypeError`.
2. `fromWire` accepts `maxDepth` (default `zorphyWireMaxDepth`) and rejects a
   wire nested past it with `FormatException` — a cyclic payload can no longer
   overflow the stack.
3. `ZorphyFilter`, `ZorphySort` and the concrete filter types speak
   `Map<String, Object?>` / `ZorphyFilter<Object?>`; no public signature in
   `zorphy_query_predicates.dart` carries `dynamic`.

## Acceptance criteria

- `ZorphyFilter.fromWire` throws `FormatException` (never raw `TypeError`) for
  non-string `op` or `field` values.
- `ZorphyFilter.fromWire` throws `FormatException` (never raw `TypeError`) for
  non-map elements or maps with non-`String` keys in nested filter expressions.
- `ZorphyFilter.fromWire` accepts a `maxDepth` bound defaulting to
  `zorphyWireMaxDepth` and throws `FormatException` when nesting exceeds it
  (including cyclic structures).
- `ZorphyFilter` and `ZorphySort` public wire APIs use `Map<String, Object?>`
  and `ZorphyFilter<Object?>` with zero `dynamic` in public signatures.
- `zorphy_annotation/api.txt` golden is updated and matches the new signatures.
- Unit tests cover malformed `op`/`field` types, non-map child entries,
  non-`String` map keys, depth-limit rejection (at `maxDepth` passing and
  `maxDepth + 1` failing), and valid round-trip serialization.
- `dart analyze --fatal-infos` and `dart test` pass in `zorphy_annotation`.

## Depth semantics

The root wire is depth 0. Each `and` / `or` element, `not` operand, and
`nested` filter is one level deeper. A wire is accepted while its depth is at
most `maxDepth`. A `nested` filter's inner map is decoded by `resolveNested`,
which applies its own bound for the nested type.
