# TDD Test List — 1290: acceptance follow-up for PR #1287

Feature: the acceptance item PR #1287 deferred to CI is actually run and
recorded. RED evidence lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | The committed `api.txt` is the API this tree generates | `zorphy/test/api/api_summary_golden_test.dart` | DONE |
| 2 | Dart-source emitters carry no `StringBuffer` | `zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart` | DONE |
| 3 | A nested index accessor keeps `?.` on nullable hops and `.` elsewhere | `zorphy/test/emission/entity_descriptor_generator/indexes_class_test.dart` | DONE |
| 4 | The full `dart test -j 2` suite passes on this commit | the whole suite (see the cycle log) | BLOCKED — host-bound: partial run `+445 -13`, every failure a 30 s timeout |
| 5 | `dart analyze --fatal-infos` is clean | `dart analyze --fatal-infos` in `zorphy`, `zorphy_annotation`, `zorphy/example` | PARTIAL — `lib` + touched tests clean; whole package needs generated fixtures |
