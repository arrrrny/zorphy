# TDD Cycle Log — #1566 reject nullable enum map keys in boundary/patch codecs

Issue: arrrrny/zorphy#1566 (PR #1632, branch `fix/issue-1566`, head
`1602ac9c7d975b107416e08a9031d9811ae321f9`). A nullable enum map key
(`Map<Status?, int>`) was emitted as JSON-incompatible
`key == null ? null : EnumName(key!).name`, which threw
`JsonUnsupportedObjectError` on encode and silently dropped entries on decode.
Fix: reject a nullable enum map key at codec emission — the boundary codec's
`classify.dart` map branch throws `StateError` so both `toWire`/`fromWire`
fail closed, and the patch envelope's `method_helpers.dart` rejects in
`_encodeKey` (encode arm) and `_readKeyValue` (decode arm), recursing into
nested maps. Non-nullable enum keys and non-enum keys are untouched.

## Cycle 1 — a nullable enum map key is rejected with a clear diagnostic

**RED evidence.** On the unfixed tree, with the PR's regression tests in place
(`zorphy/test/emission/boundary_codec_emitter/encode_test.dart`,
`zorphy/test/emission/polymorphic_patch_emitter/method_helpers_test.dart`):

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter/encode_test.dart test/emission/polymorphic_patch_emitter/method_helpers_test.dart` (base `f2547ad0`, emitter not yet fixed) →
  `00:02 +15 -2: Some tests failed.` — exactly the two #1566 rejection tests fail:
  - `encode_test.dart: a nullable enum map key is rejected with a clear diagnostic (#1566)`
  - `method_helpers_test.dart: map key encode/decode arms (#1303) a nullable enum key is rejected with a clear diagnostic (#1566)`

  The unfixed emitter emits the broken JSON-incompatible key
  (`MapEntry(key==null?null:EnumName(key!).name,e)` on the boundary arm; a
  `Map<Status?, String>` patch delta arm that decodes through the old
  nullable path), so the rejection assertions fail — the tests are genuine
  reds, not masks. 15 other tests in the two files pass.

**GREEN step.** `classify.dart` throws `StateError` on a nullable enum map key
in the map branch (both encode and decode fail closed); `method_helpers.dart`
rejects in `_encodeKey` and `_readKeyValue` and recurses into nested maps.
No generated file touched; format clean.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter/encode_test.dart test/emission/polymorphic_patch_emitter/method_helpers_test.dart test/release/wire_capability_matrix_test.dart` →
  `00:43 +32: All tests passed!` (the two #1566 rejection suites plus the
  15-row wire-capability matrix, which drops the now-invalid `tierCountsNullable`
  round-trip row).
- Sliced note: the full suite is the merge gate's job (`scripts/local_ci.sh`),
  deferred per the zorphy test-run slicing rule (one `dart test` ≤ ~6 files).

<!-- zuraffa-review: pool task 7de0703a-9625-442f-9c0d-ea92680a24a8 -->