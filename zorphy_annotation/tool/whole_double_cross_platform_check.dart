// Cross-platform check for the whole-number-double canonicalization rule (#1502).
//
// The documented rule: a whole double keeps its `.0` and canonicalizes distinct
// from the int whenever the RUNTIME can tell them apart (VM). On dart2js, int
// and a whole double are the same runtime value (`identical(2, 2.0) == true`),
// so both canonicalize to the int form and the `.0` cannot survive — a dart2js
// platform fact, not a canonicalizer bug and not a regression: the value is
// already an int before `_canonicalJson` sees it. Closing the gap for real
// needs the maintainer's #1197 decision (collapse the guarded int/double
// distinction, with the two guard tests updated) or a generator change that
// preserves the double type past `Map<String, Object?>`; this script asserts
// the rule on whichever runtime it runs on and never weakens the guard.
//
// Run on both targets:
//   VM: dart run tool/whole_double_cross_platform_check.dart
//   JS: dart compile js tool/whole_double_cross_platform_check.dart -o /tmp/x.js
//       && node /tmp/x.js
//
// Exit 0 = the documented rule holds on this runtime; a non-zero exit (an
// uncaught StateError) means it does not.

import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  // The exact canonical integer form, pinned so a JS-only regression that
  // serializes a whole number as `2e0` cannot pass (review finding).
  const intForm = '{"fields":{"v":2},"intentName":"N"}';
  final intJson = ZorphyIntentDigest.canonicalJson('N', {'v': 2});
  final dblJson = ZorphyIntentDigest.canonicalJson('N', {'v': 2.0});
  final runtimeDistinguishes = !identical(2, 2.0);

  final ok = runtimeDistinguishes
      ? intJson == intForm && dblJson.contains('"v":2.0') && dblJson != intJson
      : intJson == intForm &&
            dblJson == intForm &&
            !dblJson.contains('"v":2.0');

  print(
    'runtime: '
    '${runtimeDistinguishes ? 'VM (int and double distinguishable)' : 'dart2js (int and a whole double are one runtime value)'}',
  );
  print('int 2       -> $intJson');
  print('double 2.0  -> $dblJson');
  if (ok) {
    print('PASS: documented whole-number-double rule holds on this runtime');
  } else {
    print(
      'FAIL: the documented whole-number-double rule does not hold on this runtime',
    );
    throw StateError('rule violated on this runtime');
  }
}
