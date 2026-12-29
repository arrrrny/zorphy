#!/usr/bin/env bash
# check_kill_set_non_regression.sh — block a PR that reduces mutation coverage
# for a scoped production file (specs/562).
#
# A "scoped" file is any <file> entry in the given mutation scope manifest(s).
# For every scoped file present in the base or head mutation xunit report we
# compare killed / total mutants and the kill-set assertion count:
#   - total drops base->head            => SIMPLIFICATION (a real behavior-
#                                          preserving change removes mutants); pass.
#   - killed drops base->head (same tot) => REGRESSION: tests were deleted or
#                                          weakened; fail, naming the file.
#   - kill-set assertions drop (same tot)=> REGRESSION (FR-003): tests/assertions
#                                          were deleted while the mutant total held.
#   - zero mutants on both sides         => accounting file; pass.
# A missing/unreadable required report fails closed (exit 2). No allowlist.
#
# Report shape (mutation_test 1.8.1 xunit, xunit_report.dart): a KILLED mutant is
# a bare <testcase .../> with NO child element; only undetected survivors carry
# <failure type="undetected"> and timeout/notCovered carry <error>. So killed is
# counted as testcases with neither a <failure> nor an <error> child — NOT as
# `fail - undet`, which is always 0 against real reports.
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

# Repo root for `git grep`-based assertion counting (FR-003).
REPO="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

# Scoped files = union of <file> entries across the scope manifests.
scoped=$(
  for m in "${SCOPE[@]}"; do
    [ -f "$m" ] || { echo "kill_set_non_regression: scope '$m' not found" >&2; exit 2; }
    grep -o '<file>[^<]*</file>' "$m" | sed -E 's:</?file>::g'
  done | sort -u
)

# count_killed <report> <file> — testcases for the file with NEITHER a <failure>
# NOR an <error> child. In real mutation_test xunit a killed mutant is a bare
# <testcase/>; survivors carry <failure type="undetected"> and blocked mutants
# carry <error>. Counting `fail - undet` is wrong: both count only undetected,
# so it is always 0.
count_killed() { # <report> <file>
  local report="$1" file="$2" total notkilled
  total=$(grep -o "classname=\"$file\"" "$report" 2>/dev/null | wc -l | tr -d ' ')
  notkilled=$(grep -F "classname=\"$file\"" "$report" 2>/dev/null \
    | grep -Eo '<failure|<error' 2>/dev/null | wc -l | tr -d ' ')
  echo $(( total - notkilled ))
}
count_total() {
  grep -o "classname=\"$2\"" "$1" 2>/dev/null | wc -l | tr -d ' ' || true
}

# count_assertions <ref> <file> — FR-003 kill-set assertion count: the `test(` +
# `expect(` occurrences across the test files under the three test trees whose
# source references the scoped production file; its assertion count is the
# `test(` + `expect(` occurrences across those files. A drop with the mutant
# total unchanged is a silent reduction (A5).
#
# The scoped file arrives in the sweep's repository-root-relative spelling
# (`zorphy/lib/src/foo.dart`, what the mutation manifests and the xunit reports
# use — zuraffa_mutation_gate#78), but test sources reference it as a package
# URI (`package:zorphy/src/foo.dart`), where the `lib/` segment is stripped. A
# root-relative needle therefore never matches an import and the kill set reads
# 0 — the silent no-op. So search all three test trees for EITHER spelling and
# union the hits. Package URIs are `package:<pkg>/<rest>` for a file at
# `<pkg>/lib/<rest>`.
count_assertions() { # <ref> <file>
  local ref="$1" file="$2" pkg pkgrest package_spec needles tests
  needles="$file"
  case "$file" in
    */lib/*)
      pkg="${file%%/lib/*}"
      pkgrest="${file#*/lib/}"
      package_spec="package:${pkg}/${pkgrest}"
      needles="$file
$package_spec"
      ;;
    package:*)
      # already a package URI: package:<pkg>/<rest> -> <pkg>/lib/<rest>
      local rest="${file#package:}"
      pkg="${rest%%/*}"
      pkgrest="${rest#*/}"
      package_spec="$file"
      needles="$file
${pkg}/lib/${pkgrest}"
      ;;
  esac
  # All three test trees — the kill set of a scoped file can live in any of them
  # (zorphy_annotation/test and zorphy_migrator/test carry pairs too).
  tests=$(
    for needle in $needles; do
      git -C "$REPO" grep -lF -- "$needle" "$ref" \
        -- 'zorphy/test' 'zorphy_annotation/test' 'zorphy_migrator/test' 2>/dev/null || true
    done | sed 's/^[^:]*://' | grep -E '\.dart$' | sort -u
  )
  [ -z "$tests" ] && { echo 0; return; }
  git -C "$REPO" grep -hE '(^|[^A-Za-z0-9_])(test|expect)\(' "$ref" -- $tests 2>/dev/null \
    | wc -l | tr -d ' ' || true
}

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
    continue
  fi
  # FR-003: kill-set assertion count. The scoped file's kill set is the test
  # files under zorphy/test whose source references the production file; its
  # assertion count is the `test(` + `expect(` occurrences across those files.
  # A drop with the mutant total unchanged is a silent reduction (A5).
  ba=$(count_assertions "$BASE" "$f")
  ha=$(count_assertions "$HEAD" "$f")
  if [ "$ha" -lt "$ba" ]; then
    echo "kill_set_non_regression: REGRESSION $f kill-set assertions $ba -> $ha (total $bt -> $ht)"
    regressions=$((regressions + 1))
  fi
done <<< "$scoped"

if [ "$regressions" -gt 0 ]; then
  echo "kill_set_non_regression: $regressions scoped file(s) lost coverage" >&2
  exit 1
fi
echo "kill_set_non_regression: no coverage regression"
exit 0