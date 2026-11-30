#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCOPE_FILE="${1:-$ROOT_DIR/zorphy/mutation-scope.xml}"
TEST_TARGET="${2:-test/runtime}"

cd "$ROOT_DIR/zorphy"
dart test -j 2 "$TEST_TARGET"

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
