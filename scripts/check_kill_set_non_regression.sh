#!/usr/bin/env bash
# check_kill_set_non_regression.sh — block a PR that reduces mutation coverage
# for a scoped production file (specs/562).
#
# A "scoped" file is any <file> entry in the given mutation scope manifest(s).
# For every scoped file present in the base or head mutation xunit report we
# compare killed / total mutants:
#   - total drops base->head            => SIMPLIFICATION (a real behavior-
#                                          preserving change removes mutants); pass.
#   - killed drops base->head (same tot) => REGRESSION: tests were deleted or
#                                          weakened; fail, naming the file.
#   - zero mutants on both sides         => accounting file; pass.
# A missing/unreadable required report fails closed (exit 2). No allowlist.
#
# Usage:
#   check_kill_set_non_regression.sh --base <ref> --head <ref> \
#     --base-report <xunit> --head-report <xunit> [--scope <manifest>]...
# Exit: 0 pass, 1 regression, 2 usage/missing report.
set -euo pipefail

BASE=""; HEAD=""; BASE_REPORT=""; HEAD_REPORT=""; SCOPE=()
while [ $# -gt 0 ]; do
  case "$1" in
    --base) BASE="$2"; shift 2 ;;
    --head) HEAD="$2"; shift 2 ;;
    --base-report) BASE_REPORT="$2"; shift 2 ;;
    --head-report) HEAD_REPORT="$2"; shift 2 ;;
    --scope) SCOPE+=("$2"); shift 2 ;;
    *) echo "kill_set_non_regression: unknown argument '$1'" >&2; exit 2 ;;
  esac
done

if [ -z "$BASE" ] || [ -z "$HEAD" ] || [ -z "$BASE_REPORT" ] || [ -z "$HEAD_REPORT" ]; then
  echo "kill_set_non_regression: --base --head --base-report --head-report are required" >&2
  exit 2
fi
if [ ! -f "$BASE_REPORT" ]; then
  echo "kill_set_non_regression: base report '$BASE_REPORT' not found (fail closed)" >&2
  exit 2
fi
if [ ! -f "$HEAD_REPORT" ]; then
  echo "kill_set_non_regression: head report '$HEAD_REPORT' not found (fail closed)" >&2
  exit 2
fi

# Scoped files = union of <file> entries across the scope manifests.
scoped=$(
  for m in "${SCOPE[@]}"; do
    [ -f "$m" ] || { echo "kill_set_non_regression: scope '$m' not found" >&2; exit 2; }
    grep -o '<file>[^<]*</file>' "$m" | sed -E 's:</?file>::g'
  done | sort -u
)

# killed = testcases with a <failure> that is not type="undetected".
count_killed() { # <report> <file>
  local report="$1" file="$2" total fail undet
  total=$(grep -Fc "classname=\"$file\"" "$report" || true)
  fail=$(grep -F "classname=\"$file\"" "$report" | grep -c '<failure' || true)
  undet=$(grep -F "classname=\"$file\"" "$report" | grep -c 'type="undetected"' || true)
  echo $(( fail - undet ))
}
count_total() { grep -Fc "classname=\"$2\"" "$1" || true; }

regressions=0
while IFS= read -r f; do
  [ -z "$f" ] && continue
  bt=$(count_total "$BASE_REPORT" "$f")
  ht=$(count_total "$HEAD_REPORT" "$f")
  # Skip files that appear in neither report (not part of this report set).
  [ "$bt" -eq 0 ] && [ "$ht" -eq 0 ] && continue
  bk=$(count_killed "$BASE_REPORT" "$f")
  hk=$(count_killed "$HEAD_REPORT" "$f")

  if [ "$ht" -lt "$bt" ]; then
    echo "kill_set_non_regression: SIMPLIFICATION $f (mutants $bt -> $ht)"
    continue
  fi
  if [ "$hk" -lt "$bk" ]; then
    echo "kill_set_non_regression: REGRESSION $f killed $bk -> $hk (total $bt -> $ht)"
    regressions=$((regressions + 1))
  fi
done <<< "$scoped"

if [ "$regressions" -gt 0 ]; then
  echo "kill_set_non_regression: $regressions scoped file(s) lost coverage" >&2
  exit 1
fi
echo "kill_set_non_regression: no coverage regression"
exit 0