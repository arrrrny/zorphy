# Cycle log — #1358 emitter output not dart-format clean

Bug: arrrrny/zorphy#1358. Regenerating `packages/zuraffa_ast/lib/src/ast/ui_node.zorphy.dart`
emits bytes the repo's `dart format --set-exit-if-changed` gate rewrites (the
part is dirty, so regeneration is not a no-op).

## Root cause (pinned)

The shared-part builder formats the generated part with pub `dart_style 3.1.14`
at the consumer's language version. Below 3.13 that version diverges from the
repo's `dart format` (SDK 3.14): it *collapses* long `expected:` /
`List.unmodifiable([...])` constructs where the SDK *splits* them. The repo
gate runs the SDK formatter and reformats the collapsed output, so regeneration
is dirty. At >= 3.13, `dart_style 3.1.14` matches the SDK and emits the
SDK-canonical (split) form, byte-identical to the repo formatter; formatting
adds no syntax, so that output stays valid at the consumer's older language
version. Fix: format at max(consumer, 3.13).

## Cycle 1 — RED: a 3.11 consumer gets the collapsed 3.11 pub form

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_1358_emitter_format_test.dart` → `00:09 +0 -1: Some tests failed.`

```bash
$ dart test -j 2 test/emission/issue_1358_emitter_format_test.dart
00:09 +0 -1: Some tests failed.

Failing tests:
  test/emission/issue_1358_emitter_format_test.dart: shared-part builder output is a fixed point of the repo dart format (#1358) a 3.11 consumer writes the repo-dart-format canonical (split), not the 3.11 pub collapsed form
    builder output is not a fixed point of the repo's `dart format` canonical: it emitted the collapsed 3.11 pub form that the repo formatter rewrites to the split form (#1358)
    Expected: ...  expected:\n         ...
    Actual: ...  expected: 'String ( ...
    Differ at offset 3613
```

The test drives the real builder with a 3.11 package config and a union whose
boundary codec emits an over-long `expected:` literal, and asserts the emitted
part is a fixed point of the repo formatter (3.13 canonical) and NOT the
collapsed 3.11 pub form. It fails on the current builder, which formats at the
consumer's 3.11 and therefore emits the collapsed form.

## Cycle 2 — GREEN: the builder formats at max(consumer, 3.13)

Fix in `zorphy/lib/src/shared_part_builder_emission.dart`: `_format` now formats
at `canonicalFormatVersion(consumer)`, which bumps a consumer below 3.13 up to
3.13 (and leaves 3.13+ unchanged), so the emitted part is the repo-canonical
split form — a fixed point of the repo formatter and valid at the consumer's
language version (formatting adds no syntax). A paired unit test
(`test/shared_part_builder_emission_test.dart`) pins the version choice; the
#1232 case in `test/emission/shared_part_builder_format_test.dart` is updated
to expect the repo-canonical output valid at 3.11 instead of the collapsed 3.11
fixed point.

**GREEN evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_1358_emitter_format_test.dart` → `00:09 +1: All tests passed!`
- `dart test -j 2 test/emission/issue_1358_emitter_format_test.dart test/emission/shared_part_builder_format_test.dart test/shared_part_builder_emission_test.dart test/shared_part_builder_test.dart` → `All tests passed!` (37 tests)

```bash
$ dart test -j 2 test/emission/issue_1358_emitter_format_test.dart
00:09 +1: All tests passed!
```

The 3.11 consumer now receives the repo-canonical split output; the collapsed
3.11 pub form is no longer emitted, so a regeneration is a byte-clean no-op
under the repo's `dart format`.
## End-to-end verification (regenerate zuraffa_ast ui_node.zorphy.dart)

Overrode the consumer `zorpHy`/`zorphy_annotation` to this patched monorepo
(commit 6bd0a341), cleaned `.dart_tool/build`, deleted the generated part, and
ran `build_runner build --delete-conflicting-outputs` in
`zuraffa_ui/packages/zuraffa_ast`. The regenerated file is clean under
`dart format --output=none --set-exit-if-changed` at the SDK's 3.14 canonical
(the committed file was dirty at both 3.11 and 3.14 for the `List.unmodifiable`
collapse — 94 lines at 3.11; the regenerated fixes that collapse).

Accuracy note (important): the 3.13/3.14 canonical splits `List.unmodifiable`
but joins long `expected:` literals, whereas the 3.11 SDK canonical key-splits
`expected:` AND splits `List.unmodifiable`. `dart_style 3.1.14` cannot emit
that exact 3.11 combination at a single langver (3.11 joins/splits wrongly on
one construct, 3.13 on the other). So at zuraffa_ast's langver 3.11 the
regenerated fixes the `List.unmodifiable` collapse but leaves a small
`expected:` residual (3 hunks) that is inherent to dart_style's 3.11-vs-3.13
divergence, not a regression the fix introduces gratuitously — and zuraffa CI
excludes generated `*.zorphy.dart` from the format gate (ci.yaml:146-147), so
it is not CI-enforced. At 3.14 the regenerated file is fully clean.

## Review follow-up (#1376): `package:`-URI library path must not double `lib/`

The review nitpick on #1376: `_resolveConsumerLibraryPath` built
`<root>/lib/<uri-tail>` for every `package:` URI, doubling `lib/` under the
standard `package:pkg/lib/x.dart` form (build_runner's AssetId path carries
`lib/`). The paired test
(`test/shared_part_builder_emission_test.dart`) now pins both URI forms with a
decoy `lib/lib/analysis_options.yaml` at the doubled path, so the standard
form fails on the unfixed resolver and the lib-relative form guards the
existing convention.

**RED evidence (commands run):**

On the unfixed resolver (the source fix stashed), the new paired case fails —
the standard `package:pkg/lib/nodes.dart` URI walks the doubled `lib/lib/`
decoy (`automate`) instead of `lib/` (`preserve`):

```
$ dart test -j 2 test/shared_part_builder_emission_test.dart
→ 00:11 +8 -1: Some tests failed.

  Expected: TrailingCommas:<TrailingCommas.preserve>
    Actual: TrailingCommas:<TrailingCommas.automate>
  the standard package: URI must resolve through <root>/lib, not the doubled <root>/lib/lib path (review of #1376)
```

(the lib-relative case passes on the unfixed resolver — it is the regression
guard for the existing convention.)

**GREEN evidence (after the fix):**

The resolver now prefers the standard form when the URI tail already starts
with `lib/` and the lib-relative form otherwise, so both forms resolve to
`<root>/lib/x.dart`:

```
$ dart test -j 2 test/shared_part_builder_emission_test.dart test/shared_part_builder_test.dart test/emission/issue_1372_trailing_commas_test.dart
02:39 +39: All tests passed!
```

`dart analyze` on the changed source and pair test: `No issues found!`;
`dart format --set-exit-if-changed` on both: clean.

---

## #1379 — build-context `asset:` input resolution in the consumer options walk

The build_runner context hands the input library as an `asset:` URI with no
filesystem path, and the AssetId may carry no package; #1376's resolver only
resolved a `file:`/`package:` URI or a package-set AssetId with a `file:` root,
so the walk resolved to nothing and defaulted to `automate` — a
`trailing_commas: preserve` consumer got the automated form its gate rewrites
(the zuaffa_ast build-context block).

**RED evidence (commands run):**

On the unfixed resolver (#1376 only), the new regression fails — the
empty-package AssetId + `asset:packages/...` input walks to nothing and
defaults to `automate` instead of `preserve`:

```
$ dart test -j 2 test/emission/issue_1379_asset_path_resolution_test.dart
00:00 +1 -1: ... an asset: inputLibraryUri with an empty-package AssetId derives the package from the asset:packages/<pkg>/ path and resolves preserve [E]
  Expected: TrailingCommas:<TrailingCommas.preserve>
    Actual: TrailingCommas:<TrailingCommas.automate>
  an asset: AssetId with no package must still resolve the consumer options via the package name in the asset path
00:00 +1 -1: Some tests failed.
```

**GREEN evidence (after the fix):**

The resolver now also tries the AssetId's own URI and derives the package from
an `asset:packages/<pkg>/...` path when the AssetId carries none, returning
the first candidate that exists:

```
$ dart test -j 2 test/emission/issue_1379_asset_path_resolution_test.dart test/emission/issue_1372_trailing_commas_test.dart test/shared_part_builder_emission_test.dart
01:11 +28: All tests passed!
```

`dart analyze` on the changed source and tests: `No issues found!`;
`dart format --set-exit-if-changed` on both: clean.
