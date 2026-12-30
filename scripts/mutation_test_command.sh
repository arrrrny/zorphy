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

# The mutation ladder, cheapest first. `mutation_test` stops at the first
# command whose result is not `undetected`; this script is the manifest's single
# command, so the rungs below ARE the ladder and `set -e` is what stops it at
# the first rung that detects a mutant.
#
# This order is the fix for #1441. The old shape ran `--exclude-tags analyzer`
# and `--tags analyzer` inside Rung 1, so every mutant paid the ~76 s analyzer
# pass before the cheap pure-unit rungs (CLI, emission unit, migration, MCP
# unit, annotation suite) ever ran — and only then fell through to the ~2 m
# contract test. Now: Rung 1 (cheap broad pass) -> fast pure-unit rungs ->
# analyzer pass -> the three compiler-backed paired emitter suites; the heavy
# MCP contract test is the manifest's final command
# (zorphy/mutation-scope.xml), not duplicated in this script. A mutant the
# cheap rungs kill never reaches the analyzer pass.
#
# The narrow target cases are preserved for targeted re-runs; the manifest
# invokes this script with no argument, which runs the full ladder on
# `test/runtime`.
ANALYZER_TARGET="test/runtime/archetype_parser_evaluated_test.dart"

# Shared scope validation + format preflight (non-writing): a sweep must never
# reformat the tree it grades. Defined once so both the full ladder and the
# narrow-target path end with it — the narrow path keeps the "no scoped files"
# validation and the formatter's exit status (coderabbit review on #1662).
run_format_preflight() {
  local targets=()
  while IFS= read -r target; do
    [ -z "$target" ] && continue
    targets+=("$target")
  done < <(
    { grep -o '<file>[^<]*</file>' "$SCOPE_FILE" || true; } \
      | sed 's:^<file>\(.*\)</file>$:\1:'
  )

  if [ "${#targets[@]}" -eq 0 ]; then
    echo "mutation_test_command: no scoped files found in $SCOPE_FILE" >&2
    return 2
  fi

  dart format --output=none --set-exit-if-changed "${targets[@]}"
}

if [ "$TEST_TARGET" = "$ANALYZER_TARGET" ]; then
  # Narrow target: skip the remaining test rungs, but still run the shared
  # scope validation and format preflight, preserving the formatter's exit
  # status.
  dart test -j 2 "$ANALYZER_TARGET"
  run_format_preflight
  exit $?
fi

# Rung 1 — the broad cheap pure-unit pass on the runtime target.
dart test -j 2 --exclude-tags analyzer "$TEST_TARGET"

# --- Fast pure-unit rungs: before the analyzer pass, so a survivor of these
# never pays ~76 s first. ---

# CLI command modules + field splitter. Only the fast in-process tests are
# named (runner_test's subprocess cases and the signal-forwarding spawns are
# too costly per mutant); they run before the analyzer rung so a CLI survivor
# does not pay ~76 s first.
dart test -j 2 test/cli/commands test/cli/utils/field_parser_test.dart
# Cheap emission unit rungs (the #1303 per-file fixes): spawn-free unit files
# (~2 s each) that no ladder command reached before, so their lib files were
# ungraded. The analyzer-backed and subprocess suites stay out.
dart test -j 1 test/emission/entity_descriptor_generator/sections_b_test.dart test/contract_test/contract_test_ast_emitter/boundary_rows_test.dart test/emission/boundary_codec_emitter/encode_typeparams_test.dart test/emission/boundary_codec_emitter/towire_body_test.dart
# The paired test for lib/src/emission/wire_codec_table_emitter.dart (#1264):
# its mutants were false survivors until this rung ran.
dart test -j 2 test/emission/wire_codec_table_emitter_test.dart
# The migration suite is the oracle for v3_codemod.dart's text rewrites (#1069).
dart test -j 2 test/migration/v3_codemod_test.dart
# The polymorphic_class_emitter parts: pure unit, analyzer-free, cheap.
dart test -j 2 test/emission/polymorphic_class_emitter
# variant_scanner ($Variant -> fromTrusted retargeting), fast and ahead of the
# slow contract test.
dart test -j 2 test/emission/variant_scanner_test.dart
# MCP unit tests: the field/variant decoders and the more_tools handlers the
# fast suites leave open.
dart test -j 2 test/mcp/zorphy_mcp_server/definitions_test.dart
dart test -j 2 test/mcp/zorphy_mcp_server/more_tools_test.dart
# The annotation package's own suite: an extension the ANNOTATION tests assert
# is graded by tests that never call it otherwise. 202 tests in ~15 s, and
# only its survivors pay for it.
bash ../scripts/mutation_annotation_suite.sh
# Paired pure-unit tests for the ten paired emitter tests (#1441): seven
# emitters were promoted out of the exclusion registry into the sweep scope
# (construct_mode, json_pointer, boundary_codec, entity_fields,
# polymorphic_class, polymorphic_matcher, polymorphic_morphing) and three
# remain excluded with measured reasons (archetype_composer, lens_emitter,
# mock_fixture). The three compiler-backed suites (boundary_codec_emitter,
# mock_fixture_emitter, polymorphic_class_emitter) run in the later rung
# after the analyzer pass — they spawn a compiler / resolve dependencies —
# while these seven stay in the cheap phase as pure in-memory code_builder
# AST assertions. The entity_fields compile test was split out of
# entity_fields_generator_test.dart (it runs `dart pub get` + `dart analyze`
# on a fixture and is deliberately NOT in the ladder); the
# polymorphic_matcher/morphing paired tests are new (they were missing
# entirely).
dart test -j 2 \
  test/emission/archetype_composer_test.dart \
  test/emission/entity_fields_generator_test.dart \
  test/emission/json_pointer_emitter_test.dart \
  test/emission/lens_emitter_test.dart \
  test/emission/polymorphic_matcher_emitter_test.dart \
  test/emission/polymorphic_morphing_emitter_test.dart \
  test/emission/construct_mode_test.dart

# --- Analyzer rung: after the fast rungs, so only their survivors pay ~76 s. ---
# The analyzer-backed leg (#823 const-constructor mirroring) and the full
# analyzer-tagged runtime pass (archetype_parser_evaluated and friends).
dart test -j 2 test/parser/bare_identifier_test.dart test/parser/polymorphic_ir_test.dart test/emission/issue_823_const_constructor_test.dart test/runtime/intent_emitter_evaluated_test.dart
dart test -j 2 --tags analyzer test/runtime

# The three compiler-backed paired emitter suites (coderabbit review on
# #1662): boundary codec, mock fixture and polymorphic class run generated
# code / dependency resolution, so they stay out of the cheap phase and run
# after the analyzer pass. The heavy MCP contract test is the manifest's
# final command (zorphy/mutation-scope.xml), not duplicated in this script.

# The three compiler-backed paired emitter suites, after the analyzer pass:
dart test -j 2 \
  test/emission/boundary_codec_emitter_test.dart \
  test/emission/mock_fixture_emitter_test.dart \
  test/emission/polymorphic_class_emitter_test.dart

# Format preflight (non-writing): a sweep must never reformat the tree it
# grades. Kept as the script's final step, as before.
run_format_preflight
exit $?