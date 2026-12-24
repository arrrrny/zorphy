# Issue #1329 — nullable node elements in List/Map `toWire` (mirror Set): TDD cycle log

Feature: the boundary-codec emitter emitted a nullable NODE element in a
`List`/`Map` `toWire` without a null check (`e.toWire(...)` on a `Node?`
receiver), so the generated library failed to compile under null-safety. The
fix guards the element per element (`e == null ? null : e.toWire(...)`) in the
List/Map paths only, leaving the `Set` emission and all non-nullable output
unchanged.

Every command was run from the `zorphy/` package directory in the
`/var/tmp/issue-1329-fca27559-0c7c-4793-b2c6-2f625271fe71` clone on
`fix/issue-1329`.

---

## Cycle 1 — the regression test fails on the unfixed emitter, passes after the fix

`zorphy/test/emission/boundary_codec_emitter/encode_test.dart` (new paired test
for `encode.dart`) drives the real emitter with a node-classified
`List<Holder?>?` / `Map<String, Holder?>?` element and a compile probe that
analyzes the generated library under `--fatal-infos`.

**RED evidence**

```
$ cd zorphy && dart test test/emission/boundary_codec_emitter/encode_test.dart
00:01 +3 -3: Some tests failed.
  → `00:01 +3 -3: Some tests failed.` against the unfixed emitter; excerpt:
  List<Node?> element gets a per-element null check in toWire [E]
    Expected: contains '(e)=>e==null?null:e.toWire(depth:depth+1)'
      Actual: '...map['items']=_items.map((e)=>e.toWire(depth:depth+1)).toList();...'
  Map<String, Node?> value gets a per-element null check in toWire [E]
    Expected: contains 'e==null?null:e.toWire(depth:depth+1)'
      Actual: '...map['index']=_index.map((key,e)=>MapEntry(key,e.toWire(depth:depth+1)),);...'
  a generated List<Node?>? / Map<String, Node?>? toWire compiles under null-safety [E]
    error - emitted.dart:19:23 - The method 'toWire' can't be unconditionally
      invoked because the receiver can be 'null'. ... - unchecked_use_of_nullable_value
    error - emitted.dart:25:35 - (same, the map value)
```

The two string failures show the unguarded `e.toWire` on the nullable element
(the reported emission); the compile probe fails with the null-safety error the
issue reports (`toWire` called on a nullable receiver). The non-nullable
`List`/`Map` and `Set` tests pass on the unfixed tree (they pin the unchanged
behavior).

**GREEN:** after the minimal fix in
`lib/src/emission/boundary_codec_emitter/encode.dart` (a new
`_encodeListMapElement` guard used by the List/Map cases only):

```
$ cd zorphy && dart test test/emission/boundary_codec_emitter/encode_test.dart
00:01 +6: All tests passed!
```

The slice of the surrounding emitter suite stays green (21/21 across the
`boundary_codec_emitter` directory), and the wire-capability matrix is
unmodified by the fix (same 8-pass/6-fail on the pristine emitter — the 6 are
pre-existing and unrelated).

---

## Cycle 2 — no regression on Set / non-nullable / the matrix

The fix routes List/Map elements through a new `_encodeListMapElement` seam that
adds the guard only when the element shape is `_Shape.node` and the element type
is nullable. The `Set` case still calls `_encodeElement` directly, and
non-nullable elements skip the guard, so their emission is byte-identical.
`encode_test.dart` pins this (tests 3–5), and the `boundary_codec_emitter`
slice passes 21/21. The wire-capability matrix shows no delta from the fix.