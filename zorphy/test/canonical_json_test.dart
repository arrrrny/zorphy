import 'package:test/test.dart';
import 'package:zorphy/src/canonical_json.dart';

import 'support/canonical_json_test_suite.dart';

/// The mirrored pair for `lib/src/canonical_json.dart` (AGENTS.md rule 9): the
/// source path with the leading `lib/` and its `src/` replaced by `test/`.
///
/// The bulk of the behaviour lives in
/// `test/support/canonical_json_test_suite.dart` so the mutation sweep's home
/// (`test/runtime/canonical_json_survivors_test.dart`, the tree the scope's
/// first command runs) asserts exactly the same thing. This file also carries
/// the #1568 regression pin directly so the pair stands on its own.
void main() {
  test('an unclosed generic has no canonical JSON form (#1568)', () {
    expect(hasCanonicalJsonForm('List<int'), isFalse);
  });
  canonicalJsonTests();
}
