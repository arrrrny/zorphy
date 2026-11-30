#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCOPE_FILE="${1:-$ROOT_DIR/zorphy/mutation-scope.xml}"
TEST_TARGET="${2:-test/runtime}"

cd "$ROOT_DIR/zorphy"
# The `analyzer` tag (issue #468) marks analyzer-backed suites —
# `archetype_parser_evaluated_test.dart` stands up an AnalysisContextCollection
# per run, which would multiply tens of seconds across every mutant in the
# scope. The mutation sweep exercises the pure-unit contract only; the
# analyzer-tagged coverage still runs in the normal `dart test` gate.
dart test -j 2 --exclude-tags analyzer "$TEST_TARGET"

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
