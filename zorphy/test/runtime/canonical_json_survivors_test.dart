import '../support/canonical_json_test_suite.dart';

/// The mutation sweep's test target (`test/runtime`) reaches
/// `lib/src/canonical_json.dart` through this home; the mirrored pair is
/// `test/canonical_json_test.dart`. Both run the same shared body.
void main() => canonicalJsonTests();
