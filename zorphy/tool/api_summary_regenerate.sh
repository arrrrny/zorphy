#!/usr/bin/env bash
# Regenerate the committed `api.txt` public-API golden (issue #807), or verify
# that it still matches this tree.
#
#   tool/api_summary_regenerate.sh            # rewrite api.txt from this tree
#   tool/api_summary_regenerate.sh --check    # fail when api.txt is stale
#
# `api.txt` summarizes the exported `lib/` declarations of every public library
# PLUS the `pubspec.yaml` sections that form a consumer's contract:
# `environment` (the SDK floor), the runtime `dependencies` whose types the
# public API references (rendered as a constraint on each referenced library
# header), and `executables`. Committing it is what turns a public-API change
# from a silent behaviour difference into a diff a reviewer can read.
set -euo pipefail

package_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$package_root"

# `--allow-non-public-types` is an opt-out for the three `lib/src/` types the
# exported surface already named before this gate existed (see the comment on
# `test/api/api_summary_golden_test.dart`). Re-exporting or hiding them is an
# API change of its own; this gate's job is to make such a change visible.
case "${1:-}" in
  # No --allow-non-public-types here: api_summary validates non-public types
  # only under --check (passing the flag to --write exits 64).
  '' | --write) exec dart run api_summary --write ;;
  --check) exec dart run api_summary --check --allow-non-public-types ;;
  -h | --help)
    sed -n '2,/^set /p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'
    ;;
  *)
    echo "usage: $(basename "$0") [--write|--check]" >&2
    exit 64
    ;;
esac
