// Three full apiSummary resolutions (setUpAll + the two tests) cost more than
// dart test's 30 s per-test default under host load — the same flake the zorphy
// copy guards with a 3-minute @Timeout (Hard Rule 4: the clock is host load,
// not a verdict). Without this the annotation-suite rung kills the golden at
// 30 s and aborts the whole mutation baseline.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:api_summary/api_summary.dart';
import 'package:test/test.dart';

/// Public-API golden gate (issue #1113).
///
/// `api.txt` is this package's exported surface in one artifact: every exported
/// `lib/` declaration plus the `pubspec.yaml` sections that form a consumer's
/// contract. An accidental API change lands as a reviewable diff instead of
/// quietly, and a deliberate one is visible in review.
///
/// Regenerate with `tool/api_summary_regenerate.sh` (or, equivalently,
/// `dart run api_summary --write`) from the package root.
void main() {
  test('the committed api.txt is the API this tree generates', () async {
    final committed = File('api.txt');
    expect(
      committed.existsSync(),
      isTrue,
      reason:
          'api.txt is committed at the package root; generate it with '
          '`tool/api_summary_regenerate.sh`.',
    );

    final summary = await apiSummary(Directory.current.path);
    final actual = ApiSummaryFormat.text.format(summary);

    expect(
      actual,
      committed.readAsStringSync(),
      reason:
          'api.txt does not match the public API this tree generates.\n\n'
          'A public API change is a product change: either it is unintended, '
          'or it is intended and belongs in this diff.\n'
          'To update the golden file, run:\n'
          '  tool/api_summary_regenerate.sh',
    );
  });

  test('regeneration is deterministic', () async {
    final first = ApiSummaryFormat.text.format(
      await apiSummary(Directory.current.path),
    );
    final second = ApiSummaryFormat.text.format(
      await apiSummary(Directory.current.path),
    );
    expect(
      second,
      first,
      reason:
          'Two regenerations of an unchanged tree must be byte-identical — a '
          'non-deterministic summary would flag every unrelated PR.',
    );
  });
}
