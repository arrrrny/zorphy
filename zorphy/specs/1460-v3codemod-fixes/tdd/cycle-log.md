# Cycle Log — 1460: V3Codemod AST bugs (zorphy issue #1460)

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-29. Branch `fix/issue-1460`. Pool task
`f70566d6-9a06-4608-b7db-7b8a224e9326` (REQUEUE; judged fresh by
`heartbeatAt`, never cancelled).

---

## The round

`zorphy/lib/src/migration/v3_codemod/` had AST rewriting bugs that break real
v2->v3 migrations. The six acceptance criteria (issue #1460) map to these
behaviours; each has a regression test (mirrored in
`zorphy/test/migration/v3_codemod_1460_regression_test.dart`, plus updated
pre-existing assertions in `migrate_v3_test.dart` / `migrate_v3_runner_test.dart`
where the acceptance changed the expected output).

1. Strip ALL leading `$` in `_generatedName` and `isNode`.
2. Use `_annotationName(meta)` (preserving the import prefix) in every scanner
   and `PartDirectiveCleaner`.
3. Restrict `_declaresId` to non-generic `String`/`int`; preserve
   `explicitSubTypes:` on the union base; omit the redundant `principalKey:` on
   acyclic subtypes (cyclic keeps 2 keys).
4. Map `@JsonKey(includeIfNull:, unknownEnumValue:)` to `@ZorphyField(...)`.
5. Lexical scope in the codec rewriter; handle `PrefixedIdentifier` /
   `PropertyAccess` / tear-offs; TODOs for unmigratable v2 APIs.
6. Deterministic span sort `(b.start desc, b.end desc)`; resolve same-package
   `package:` URIs via `pubspec.yaml`.

## RED (before the fixes)

Three cycles were reproduced with real red output; the rest are pinned by
regression tests that fail on the pre-fix code (see GREEN for the full green
suite).

**RED 1 — tear-off not rewritten (acceptance 5).**
`dart test test/migration/v3_codemod_1460_regression_test.dart --name "tear-off"`
before the fix:
```
Expected: contains 'user.toWire'
Actual: '... final g = user.toJson; ...'
Which: does not contain 'user.toWire'
```
Root cause: `user.toJson` is a `PrefixedIdentifier` (not a `PropertyAccess`),
and the base visitor does not recurse into variable initializers, so the
tear-off was never visited and `_resolve` treated every `PrefixedIdentifier`
as an import-prefix static type (`p.User`), returning `null` for
`user.toJson`.

**RED 2 — generic typedef alias misclassified (acceptance 3).**
`dart test test/migration/v3_codemod_test.dart --name "generic typedef alias"`
before the fix:
```
Expected: Set:['$User']
Actual: Set:[]
Which: does not contain '$User'
```
Root cause: the new `_isPrincipalKeyType` rejected any `NamedType` with
`typeArguments` and any generic alias without substituting, so
`Identity<String>` (alias `Identity<T> = T`) was not recognised as a `String`
key.

**RED 3 — same-package `package:` URI not resolved (acceptance 6).**
With the old `_resolveDirectiveUri` (null for any URI containing `:`), a subtype
reached through a same-package `package:` import was not linked:
```
Expected: contains 'streamed.dart:3:1:'
Actual: 'Nothing to migrate — no v2 constructs found.'
```

## GREEN (after the fixes)

Smallest change set, keeping every other behavior identical:

1. `codemod_codecs.dart` — `visitVariableDeclarationList` visits each
   initializer explicitly (the base visitor does not recurse); `_resolve`
   resolves a `PrefixedIdentifier` prefix as an expression before falling back
   to the import-prefix static type; new `visitPrefixedIdentifier` rewrites
   `user.toJson` -> `user.toWire` (skipping call targets, which
   `visitMethodInvocation` handles). Fixed the tear-off and the
   `final u = User.fromJson(m)` inferred-receiver path.
2. `codemod_nullability.dart` — `_isPrincipalKeyType` substitutes generic
   typedef arguments (re-adding `_resolveAlias`) while keeping the strict
   non-nullable `String`/`int` endpoint, so `Identity<String>` is a key and
   `Identity<String?>` / `DateTime` / generics are not.
3. `codemod_entity_scan.dart` — `_explicitSubTypesSource` carries variants into
   `@ZorphyUnion(explicitSubTypes: ...)`; `_omitsPrincipalKey` omits the
   redundant key on acyclic subtypes (cyclic keeps 2). `_declaresId` /
   `_isPrincipalKeyType` in `codemod_nullability.dart` restrict keys to
   non-generic `String`/`int` via same-file typedefs.
4. `codemod_json_key.dart` — carries `includeIfNull` / `unknownEnumValue` to
   `@ZorphyField`; only truly unsupported options become TODOs.
5. `codemod_codecs.dart` — scoped `_CodecRewriter` (frames for top-level
   functions/methods, class-field map, prefixed/PropertyAccess/conditional
   receiver resolution, inferred locals, deterministic `_apply` sort
   `b.start desc` then `b.end desc`); v2-API TODOs for `toJsonLean`,
   `patchWith*`, `compareTo*`, `changeTo*`, `XPatch.create`, union `when`.
6. `migrate_v3_runner.dart` — `_resolveDirectiveUri` resolves a `package:`
   URI against the nearest `pubspec.yaml` when its name matches the file's
   package (same-package), else null; `_packageRootOf` / `_pubspecName`
   helpers.

Verification (all green):

- `dart test test/migration/` (7 files) -> `00:02:27 +187: All tests passed!`
  (includes the 20-test regression file, the 3 updated `migrate_v3_test`
  assertions, and the 2 new runner package: tests).
- The new runner package: test was red-checked: reverting
  `_resolveDirectiveUri` to the old null-for-`package:` made it fail with
  `Nothing to migrate — no v2 constructs found.`
- `dart analyze` on all eight changed lib files and the four changed test files:
  `No issues found!` (the whole-package analyze reports only the pre-existing
  `test/audit/_golden_matrix_probe.dart`, which needs build_runner generation
  and is untouched by this diff).
- `dart format --set-exit-if-changed` on the touched paths: clean.

Note: acceptance 5 names `_TypedVariableVisitor`; the scoped
`_CodecRewriter` (frames) implements the same behavior and is the
replacement for the flat visitor removed in this round — the class name
deviates but every acceptance behavior it names is covered by the tests
above.
