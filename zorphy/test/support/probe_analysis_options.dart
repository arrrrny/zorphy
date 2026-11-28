// Shared test support: the analysis options a generated-code probe fixture
// runs `dart analyze` under.
//
// The emission suites extract generated source into a standalone `emitted.dart`
// inside a throwaway probe package and analyze it with `dart analyze
// --fatal-infos` — the issue's acceptance gate (the generated code compiles and
// is clean). A probe with no `analysis_options.yaml` of its own inherits the
// package's `zorphy/analysis_options.yaml`, which is the HAND-WRITTEN-source
// contract: the package excludes its own generated files (`**/*.g.dart`,
// `**/*.zorphy.dart`) from that analysis precisely because generated code is not
// held to the hand-written style rules.
//
// One of those rules, `prefer_final_locals`, false-positives on switch
// EXPRESSION pattern variables (`NetworkFailure _node => …`) in the analyzers
// bundled with Dart 3.12.0 and 3.13.3 — a pattern binding is immutable and
// cannot be marked `final`, so the lint's suggestion is unsatisfiable. The
// analyzer fixed the false-positive by 3.14.0 (the committed lock's 14.7.0), so
// the suite was green on `stable` while the 3.12.0 / 3.13.3 CI legs (which
// `dart pub get` a fresh analyzer per SDK) failed. The `generated_code_sdk_compat`
// matrix (issue #365) is what surfaced the split.
//
// `writeProbeAnalysisOptions` gives every probe the generated-code contract:
// the same strict type-safety floor the package demands of consumers, the same
// correctness lints, MINUS `prefer_final_locals` — matching the example
// package's own `analysis_options.yaml`, which likewise does not enable it. This
// is not a weakened gate: the contract lints the constitution names
// (`unnecessary_question_mark`, `unused_import`, `unnecessary_cast`) and the
// strict language modes all stay on; only the one unsatisfiable style lint is
// dropped, exactly as the package already does for its generated output.

import 'dart:io';

/// Writes an `analysis_options.yaml` into [probeDir] so a generated-code probe
/// analyzes under the generated-code contract instead of inheriting the
/// package's hand-written-source options.
void writeProbeAnalysisOptions(String probeDir) {
  File('$probeDir/analysis_options.yaml').writeAsStringSync(
    'analyzer:\n'
    '  language:\n'
    '    strict-casts: true\n'
    '    strict-raw-types: true\n'
    '    strict-inference: true\n'
    'linter:\n'
    '  rules:\n'
    '    - throw_in_finally\n'
    '    - unrelated_type_equality_checks\n'
    '    - avoid_empty_else\n'
    '    - valid_regexps\n'
    '    - await_only_futures\n'
    '    - avoid_dynamic_calls\n'
    '    - file_names\n',
  );
}
