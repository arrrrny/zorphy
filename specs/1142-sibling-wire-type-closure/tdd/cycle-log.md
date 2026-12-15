# TDD Cycle Log — 1142: a sibling-declared wire type is classified as a nested node

Scope: `zorphy/lib/src/shared_part_builder.dart`.

Every command in this log runs from the `zorphy/` package directory.

Root cause: `_samePackageClosure` walked a library's **imports** only. A wire
type reached through a barrel **export** was therefore absent from the resolved
closure, so (a) its archetype was not a node of the IR and (b) in a real build
its generated part is an output of the same build phase and unreadable, leaving
the field's `DartType` an `InvalidType`. `_wireElementTypes` sees no element,
`classify` falls back to `scalar`, and the codec writes the live object onto the
wire (`map['failure'] = this.failure;`) while decoding through `_boundaryAs`.

## Cycle 1 — RED: a sibling wire type behind a barrel export

`test/emission/shared_part_builder_test.dart`, group
`sibling-declared wire type through an export`: the fixture resolves
`nodes.dart` while `sibling.zorphy.dart` does not exist (the same-phase
invisibility a real build has), with `sibling.dart` reachable only through
`barrel.dart`'s export.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/emission/shared_part_builder_test.dart --plain-name 'the field encodes and decodes through the sibling codec'
```

```text
Which: does not contain 'map['sibling'] = this.sibling.toWire(depth: depth + 1, maxDepth: maxDepth);'
  the encoder must not write the live object onto the wire
→ 00:04 +0 -1: Some tests failed.
```

## GREEN: the closure follows exports

After `_samePackageClosure` follows `libraryExports` alongside `libraryImports`,
the sibling archetype is a node of the resolved IR, so `_resolveKnownNodes`
names it and the classifier emits the nested codec:

```bash
dart test -j 2 test/emission/shared_part_builder_test.dart --plain-name 'the field encodes and decodes through the sibling codec'
```

```text
00:06 +1: All tests passed!
```

## Cycle 2 — RED: the round trip through `jsonEncode` and the generated `fromWire`

`test/generation/issue_1142_sibling_wire_round_trip_test.dart` drives the REAL
builder for both fixture libraries, assembles the written parts into a runnable
program and runs it: `Holder.fromTrusted(...)`, `jsonEncode(holder.toWire())`,
then `Holder.fromWire(jsonDecode(...))` and an equality check.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/generation/issue_1142_sibling_wire_round_trip_test.dart
```

```text
00:06 +0 -1: a sibling-declared wire type round-trips through jsonEncode [E]
→ 00:06 +0 -1: Some tests failed.
```

## GREEN: encoded map survives jsonEncode and decodes back

```bash
dart test -j 2 test/generation/issue_1142_sibling_wire_round_trip_test.dart
```

```text
00:06 +1: All tests passed!
```

## Adjacent suites re-run green

`test/emission/shared_part_builder_format_test.dart` and
`test/parser/shared_part_builder_cache_test.dart`: `00:14 +11: All tests
passed!`. `test/emission/shared_part_builder_test.dart` carries one
pre-existing failure unrelated to this change (`json_serializable` annotation
resolution in the fixture), reproduced identically on the unmodified base.

## Cycle 3 — RED: a hidden or shadowed same-named archetype reclassifies an unrelated field

Review follow-up on #1143: following exports widened the node-name set, so an
archetype the library cannot actually address could lend its clean name to a
field that names a different declaration (a nested-node classification emits
`toWire`/`fromWire` calls the field's real type does not declare).
`test/shared_part_builder_test.dart` is the mirrored pair of
`lib/src/shared_part_builder.dart` (AGENTS.md §3.9). It resolves `nodes.dart`
with a plain local `Sibling` (no codec) beside a barrel-exported `$Sibling`:

- the barrel export carries `hide Sibling`, and
- the barrel is a plain `export 'sibling.dart';` while the local class
  shadows the name.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/shared_part_builder_test.dart
```

```text
Which: does not contain 'map['sibling'] = this.sibling;'
  the local Sibling declares no wire codec
...
00:24 +1 -2: Some tests failed.

Failing tests:
  test/shared_part_builder_test.dart: same-package closure a hidden export does not make its archetype addressable
  test/shared_part_builder_test.dart: same-package closure a local class keeps its identity over a same-named archetype
```

## GREEN: only addressable node names reach the classifier

`visibleNodeNames(library, ir)` keeps a node's clean name only when the name
reaches the library through an import (combinators honored on the import and on
every export edge) AND the library's scope resolves it to the node's own
declaration. An unresolved name is kept: a sibling's generated part is
unreadable in the same build phase, and the archetype is exactly what the
field means. `ArchetypeComposer.compose` threads the set into
`_resolveKnownNodes`, so a hidden or shadowed archetype never classifies a
field as a nested node.

```bash
dart test -j 2 test/shared_part_builder_test.dart
```

```text
00:21 +6: All tests passed!
```
