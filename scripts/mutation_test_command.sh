#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# `--print-scope-files` prints the exact list the format preflight below
# consumes, so a release test asserts against THIS extraction instead of
# re-deriving it with its own regex and staying green while this one drifts.
if [ "${1:-}" = "--print-scope-files" ]; then
  SCOPE_FILE="${2:-$ROOT_DIR/zorphy/mutation-scope.xml}"
  { grep -o '<file>[^<]*</file>' "$SCOPE_FILE" || true; } \
    | sed 's:^<file>\(.*\)</file>$:\1:'
  exit 0
fi

SCOPE_FILE="${1:-$ROOT_DIR/zorphy/mutation-scope.xml}"
TEST_TARGET="${2:-test/runtime}"

cd "$ROOT_DIR/zorphy"
# This script is the FAST PURE-UNIT rung of the sweep ladder (issue #1441).
# The analyzer-backed legs and the heavy contract/compiler suites are separate
# commands in zorphy/mutation-scope.xml, ordered AFTER this script and before
# nothing else heavy — so every mutant is killed by a cheap pure-unit rung
# first and no mutant pays the ~76 s analyzer pass (or the ~2 m contract suite)
# before the cheap rungs have had their turn.
#
# Why the analyzer/heavy live in the manifest and not here: mutation_test runs
# each <command> as its own process with its own timeout, and the baseline run
# (unmodified code) executes every command. A single script holding the whole
# ladder — including the ~2 m contract and ~90 s compiler suites — is one command
# whose baseline exceeds the harness's per-command timeout and aborts the sweep
# before any mutant is graded. Keeping the cheap rungs here (one fast command)
# and the analyzer/heavy as separate ordered commands keeps each under its
# timeout and preserves the cheapest-first order.
#
# A narrowed `TEST_TARGET` (one analyzer suite) needs only that one command: the
# cheap pass would select nothing, and `dart test` answers "No tests match" with
# a non-zero exit — mutation_test counts a non-zero exit as "mutant killed", so
# the sweep would report 100% killed while testing nothing.
ANALYZER_TARGET="test/runtime/archetype_parser_evaluated_test.dart"
if [ "${TEST_TARGET}" = "$ANALYZER_TARGET" ]; then
  dart test -j 2 "$ANALYZER_TARGET"
  exit 0
fi

# The example package must be resolved before the mock_fixture_emitter tests:
# they write and run generated programs inside example/ and need its package
# config. Resolve it on first use in a fresh checkout; skip once present so the
# common (CI) path stays a no-op.
if [ ! -f "$ROOT_DIR/zorphy/example/.dart_tool/package_config.json" ]; then
  (cd "$ROOT_DIR/zorphy/example" && dart pub get >/dev/null 2>&1) || echo "warning: failed to resolve example/; mock_fixture_emitter tests may fail" >&2
fi

# --- Rung 1: fast pure-unit runtime (the bulk kill, ~2 s per mutant) ---------
dart test -j 2 --exclude-tags analyzer "$TEST_TARGET"

# --- Fast pure-unit rungs (issue #1441): all of these BEFORE the analyzer ----
# CLI command modules and the field splitter (their paired tests; the subprocess
# runner cases and signal-forwarding spawns are too costly per mutant).
dart test -j 2 test/cli/commands test/cli/utils/field_parser_test.dart
# The #1303 per-file fixes: four spawn-free unit files that no other rung ran.
dart test -j 1 test/emission/entity_descriptor_generator/sections_b_test.dart test/contract_test/contract_test_ast_emitter/boundary_rows_test.dart test/emission/boundary_codec_emitter/encode_typeparams_test.dart test/emission/boundary_codec_emitter/towire_body_test.dart
# The paired test for wire_codec_table_emitter.dart (#1264).
dart test -j 2 test/emission/wire_codec_table_emitter_test.dart
# The migration oracle for lib/src/migration/v3_codemod.dart (#1069).
dart test -j 2 test/migration/v3_codemod_test.dart
# The polymorphic_class_emitter paired directory (pure unit, analyzer-free).
dart test -j 2 test/emission/polymorphic_class_emitter
# variant_scanner ($Variant -> fromTrusted retargeting), fast and ahead of the
# slow contract test.
dart test -j 2 test/emission/variant_scanner_test.dart
# MCP field/variant decoders + validation, the cheapest rung covering them.
dart test -j 2 test/mcp/zorphy_mcp_server/definitions_test.dart
# more_tools handlers the fast suites leave open.
dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart
# #1441: the paired pure-unit tests for the two emitters that were excluded on
# a false "spawns a compiler" claim — polymorphic_matcher / polymorphic_morphing.
dart test -j 2 test/emission/polymorphic_matcher_emitter_test.dart
dart test -j 2 test/emission/polymorphic_morphing_emitter_test.dart
# #1441: the pure-AST half of the entity_fields emitter test (the compiler spawn
# lives in *_compiler_test.dart, a separate heavy command in the manifest).
dart test -j 2 test/emission/entity_fields_generator_test.dart
# #1441: the remaining excluded emitters' paired tests (all pure unit), so
# promoting them to the manifest actually grades them — they were excluded and
# ungraded. polymorphic_class_emitter's pure-unit directory ran above.
dart test -j 2 test/emission/archetype_composer_test.dart test/emission/archetype_composer
dart test -j 2 test/emission/boundary_codec_emitter_test.dart test/emission/boundary_codec_emitter
dart test -j 2 test/emission/json_pointer_emitter_test.dart
dart test -j 2 test/emission/lens_emitter_test.dart
dart test -j 2 test/emission/mock_fixture_emitter_test.dart test/emission/mock_fixture_emitter
dart test -j 2 test/emission/construct_mode_test.dart
# The zorphy_annotation package's own suite (the runtime legs reach annotation
# files only through zorphy tests). Cheap, still before the analyzer pass.
bash "$ROOT_DIR/scripts/mutation_annotation_suite.sh"

targets=()
while IFS= read -r target; do
  [ -z "$target" ] && continue
  targets+=("$target")
done < <(
  { grep -o '<file>[^<]*</file>' "$SCOPE_FILE" || true; } \
    | sed 's:^<file>\(.*\)</file>$:\1:'
)

if [ "${#targets[@]}" -eq 0 ]; then
  echo "mutation_test_command: no scoped files found in $SCOPE_FILE" >&2
  exit 2
fi

dart format --output=none --set-exit-if-changed "${targets[@]}"