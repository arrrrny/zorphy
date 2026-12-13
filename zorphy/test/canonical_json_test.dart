import 'support/canonical_json_test_suite.dart';

/// The mirrored pair for `lib/src/canonical_json.dart` (AGENTS.md rule 9): the
/// source path with the leading `lib/` and its `src/` replaced by `test/`.
///
/// The body lives in `test/support/canonical_json_test_suite.dart` so the
/// mutation sweep's home (`test/runtime/canonical_json_survivors_test.dart`,
/// the tree the scope's first command runs) asserts exactly the same thing.
void main() => canonicalJsonTests();
