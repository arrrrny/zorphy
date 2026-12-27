# Cycle Log — 1399: cross-library abstract bases got `fromTrusted`/`copyWith` that do not exist

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-27. Issue: arrrrny/zorphy#1399
("Acceptance follow-up for PR #1386"). Branch `fix/issue-1399`.

---

## The bug (red)

The shared-part builder resolved each library's hierarchy in isolation, so a
cross-library base (`Shape` in `base_shape.dart`, with `Intermediate`/`Circle`
in other libraries) was misclassified as a concrete leaf. It was emitted as
`abstract base class` (correct modifier) but the mock / boundary-codec /
copyWith-carrier emitters still emitted leaf-shaped bodies against it:

- `ShapeMockData.single()` called `Shape.fromTrusted(...)` — an abstract type
  has no such constructor.
- `Shape.fromWire` called `Shape.fromTrusted(...)`.
- `_ShapeCopyWith.call` / the lenses / fields / descriptor called
  `root.copyWith(...)` — the base had no `copyWith` getter.

`dart analyze` over the generated `example/lib/crosslib/` (with the zorphy
parts un-excluded) reported **19 issues**, all `undefined_method` for
`fromTrusted`/`copyWith` on the two abstract bases.

**RED evidence (before the fix):**
- generated `base_shape.zorphy.dart`: `Shape.fromTrusted` at fromWire/copyWith
  impl/mock; `root.copyWith` in resolvePath/lenses/fields/descriptor.
- `dart analyze lib/crosslib/` (un-excluded): 19 issues (12 errors, 2 unused
  `_XCopyWith` warnings for the orphan impls, etc.).

## GREEN step

Implemented, smallest change set that keeps single-library behavior identical:

1. `lib/src/emission/construct_mode.dart` (new) — `ConstructMode`
   (`self`/`dispatchLocal`/`foreignBase`) + `descendantLeaves`, deciding per
   node from the FULL graph (`foreignBase` = non-leaf with no local leaf) but
   walking only LOCAL children (a part may only reference what it imports).
2. `mock_fixture_emitter/class_spec.dart` + `collection_seeds.dart` — stub
   (`UnsupportedError`) for a `foreignBase`; dispatch arms are now
   DESCENDANT leaves (fixing a self-recursion where the closure leaf looked
   like a rotation arm), `self` for a full leaf, dispatch for a local
   non-leaf.
3. `boundary_codec_emitter/emit_stage.dart` — `fromWire` stubs for a
   `foreignBase` (same full-graph decision), threaded `fullIr` through
   `emitJsonAliases`/`emitCodec`.
4. `polymorphic_class_emitter/class_emit_stage.dart` +
   `class_spec_stage.dart` + `class_value_members.dart` +
   `class_equality_members.dart` — a cross-library non-leaf base emits an
   ABSTRACT `XCopyWith get copyWith` (with `@override` when its parent is one)
   and an INTERFACE-ONLY carrier (no `_XCopyWith` impl, which called the
   base's non-existent `fromTrusted`); its leaf children `@override` the
   concrete getter. Single-library non-leaves (no foreign child) are
   untouched (still no carrier/getter, still `sealed`).
5. `archetype_composer/class_fragments.dart` — threads the full graph
   (`classIr`) to the mock and codec emitters.

Also fixed a latent self-recursion the stub path exposed: dispatch arms must
be descendant leaves, never the node itself.

**GREEN re-run:**
- `dart analyze lib/crosslib/` (parts un-excluded): **No issues found!**
- generated `ShapeMockData.single` is now a documented stub (throws), not a
  self-recursive dispatch; `Shape.fromWire` stubs; `Shape` has
  `abstract base class Shape` + `ShapeCopyWith get copyWith;` +
  `abstract interface class ShapeCopyWith` (no impl); `Circle` stays
  `final class Circle extends Intermediate` with `@override copyWith`.
- `dart test test/generation/issue_278_cross_library_base_merge_test.dart` →
  **10/10 pass**, including a new hermetic probe that copies the whole
  crosslib incl `use_circle.dart`, asserts `dart analyze` is clean AND runs
  `Circle.fromTrusted(color:'red', radius:1.0)` as a `Shape` → prints OK.
- new paired `test/emission/construct_mode_test.dart` → 4/4 pass (self /
  dispatchLocal / foreignBase / no-self-recursion).
- golden (`entity_and_value_golden_test`) 21/21 — single-library sealed
  hierarchies unchanged (`EmailNotification` still `sealed`, no carrier).

**Disclosed not run here:** the full zorphy suite (the merge gate's job per
the repo's test-run slicing rule). Slices above cover the changed emitters'
direct tests, the golden, the mock/hierarchy generation, and the #278
compile+run probe.
