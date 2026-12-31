# TDD Test List — 1563: deep equality/hash on element-level patch ops

Feature: list/set/map patch ops (`ListUpdateAt`, `ListUpsert`, `SetAdd`,
`SetRemove`, and their map counterparts) compare and hash their element by
deep equality, so equal-by-value instances hash equally and cyclic elements
stay depth-shifted/unequal instead of looping. RED evidence for each cycle
lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

All rows live in `zorphy_annotation/test/list_patch_op_test.dart`,
`zorphy_annotation/test/set_patch_op_test.dart` and
`zorphy_annotation/test/map_patch_op_test.dart`.

| # | Behavior | Test | Status |
|---:|---|---|---|
| 1 | `ListUpdateAt` matches on index + deep-equal element; `ListUpsert` on index/key/deep-equal value | `ListUpdateAt: index + deep-equal element`, `ListUpsert: index, key and deep-equal value` | COMPLETE |
| 2 | Nested/cyclic patch elements: a depth-shifted twin stays unequal, and the ops stay hash-consistent | `nested depth: element is a list containing a list`, `cyclic element: a depth-shifted twin stays unequal`, `ListUpdateAt: cyclic element stays hash-consistent`, `ListUpsert: cyclic value stays hash-consistent` | COMPLETE |
| 3 | Set add/remove semantics: insert/remove without mutating the target; absent remove is the identity; distinct equal instances compare and hash equal; different contents/length/op kind/non-Set op are unequal; cyclic values stay unequal; negative control | `add inserts and remove drops, neither mutating the target`, `remove of an absent element is the identity`, `two equal, distinct instances compare equal and hash equal`, `different contents are unequal`, `a different length is unequal even with overlapping contents`, `a different op kind is unequal`, `a non-SetPatchOp is unequal`, `SetAdd: two distinct [1] values are equal, hashCode matches`, `SetRemove: two distinct [1] values are equal, hashCode matches`, `cyclic value: a depth-shifted twin stays unequal`, `negative control: deeply unequal values are not equal` | COMPLETE |
| 4 | Map patch ops: distinct values compare/hash equal; nested map values; cyclic values stay unequal; negative control | `two distinct [1] values are equal, hashCode matches`, `nested depth: value is a map holding a list`, `cyclic value: a depth-shifted twin stays unequal`, `negative control: deeply unequal values or keys are not equal` | COMPLETE |

## Not in this PR (named, not silently dropped)

- **A full mutation sweep of the patch-op equality/hash implementations.**
  The files are graded by the merge gate; this PR extends the deep-equality
  assertions, not their scope.