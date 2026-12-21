import 'dart:io';

import 'package:test/test.dart';

/// `scripts/local_ci.sh` - the overall gate budget (issue #1234).
///
/// `scripts/gate-run.sh` reads the repo's gate budget from a
/// `# gate-timeout: <seconds>` header in `scripts/local_ci.sh` and falls back
/// to 5400s when the header is absent. The full zorphy suite had only reached
/// job 12/21 after 90 minutes of advancing CPU (no hang), so the fallback
/// killed the gate before it could certify the suite. Declaring the budget
/// doubles it to 10800s; a repo that declares nothing still gets the fallback.
void main() {
  final script = File('${Directory.current.parent.path}/scripts/local_ci.sh');

  test('declares an overall gate budget of at least 10800s', () {
    // The exact shape gate-run.sh greps for: '^# *gate-timeout: *[0-9]+'.
    final match = RegExp(
      r'^# *gate-timeout: *([0-9]+)',
      multiLine: true,
    ).firstMatch(script.readAsStringSync());

    expect(
      match,
      isNotNull,
      reason: 'no "# gate-timeout:" header: gate-run.sh falls back to 5400s',
    );
    expect(int.parse(match!.group(1)!), greaterThanOrEqualTo(10800));
  });
}
