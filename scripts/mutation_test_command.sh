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
# The sweep runs as a LADDER of test commands, cheapest first. mutation_test
# (lib/src/core/test_runner.dart `run`) stops at the first command whose result
# is not `undetected`, so a mutant is killed by whichever command detects it and
# the expensive command only ever runs for the survivors of the cheap one.
#
# Why a ladder and not one command (issue #468): the analyzer-backed suite
# (`archetype_parser_evaluated_test.dart`) is the ONLY coverage for
# `lib/src/parser/archetype_parser.dart`, and one run of it costs ~76 s —
# running it for all ~1029 mutants would add ~21 h to the gate and was rightly
# called out at review. Excluding it outright (the previous shape) left the 38
# parser mutants undetected, because the pure-unit suite never exercises the
# analyzer element API the parser is built on.
#
# So: the pure-unit runtime suite kills almost everything in ~2 s per mutant,
# and only the survivors — in practice the archetype-parser mutants — pay for
# one analyzer run. The `analyzer` tag stays on the suite so the ordinary
# `dart test` gate still reaches those tests.
#
# The second command runs the analyzer-tagged suites ALONE, not the whole
# target: the survivors of the first command are exactly the mutants the
# pure-unit contract does not cover, so re-running the whole target would
# charge every survivor for the pure-unit suite twice over (it was just run)
# and would also drag in analyzer suites that the pure-unit pass excludes but
# that cover OTHER files. `declared_type_text_evaluated_test.dart` is exactly
# such a file: analyzer-backed, untagged, and it trips its 30 s per-test
# timeout under host load — a flake there aborts the sweep with "test commands
# failed with unmodified code", which reads as a red gate for a PR that never
# touched it.
#
# A narrowed `TEST_TARGET` (one analyzer suite) needs only one command: the
# cheap pass would select nothing, and `dart test` answers "No tests match"
# with a non-zero exit — mutation_test counts a non-zero exit as "mutant
# killed", so the sweep would report 100% killed while testing nothing.
ANALYZER_TARGET="test/runtime/archetype_parser_evaluated_test.dart"
if [ "${TEST_TARGET}" = "$ANALYZER_TARGET" ]; then
  dart test -j 2 "$ANALYZER_TARGET"
else
  dart test -j 2 --exclude-tags analyzer "$TEST_TARGET"
  dart test -j 2 --tags analyzer "$TEST_TARGET"
fi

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
