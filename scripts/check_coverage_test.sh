#!/usr/bin/env bash
# Regression test for scripts/check_coverage.sh (issue #1686).
#
# An off-platform-calibrated coverage floor shortfall is PLATFORM-INCONCLUSIVE,
# not a red: the engine prints `zci-off-platform-inconclusive` and exits 1, and
# the gate must report that explicitly without failing. A real on-platform floor
# shortfall (no marker) or a red suite (exit 3) must still fail.
#
# Each scenario runs the REAL check_coverage.sh against the REAL zci engine on a
# tiny package with a genuine coverage gap, so the marker and exit codes are the
# engine's own, not a stub.
set -euo pipefail

SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/check_coverage.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# Tiny package: one never-called line, so it lands at 50% under a 100% floor.
mkpkg() {
  local p="$1" root="$2"
  mkdir -p "$root/$p/lib" "$root/$p/test"
  printf 'name: %s\nenvironment:\n  sdk: ^3.0.0\ndev_dependencies:\n  test: ^1.25.0\n' \
    "$p" > "$root/$p/pubspec.yaml"
  printf 'int add(int a, int b) => a + b;\n\nint neverCalled(int a) => a * 2;\n' \
    > "$root/$p/lib/$p.dart"
  printf 'import "package:%s/%s.dart";\nvoid main() { if (add(1, 2) != 3) throw StateError("add"); }\n' \
    "$p" "$p" > "$root/$p/test/${p}_test.dart"
  echo 100 > "$root/$p/coverage-floor.txt"
}

# Package with a deliberately failing test (red suite), for scenario E.
mkredpkg() {
  local p="$1" root="$2"
  mkdir -p "$root/$p/lib" "$root/$p/test"
  printf 'name: %s\nenvironment:\n  sdk: ^3.0.0\ndev_dependencies:\n  test: ^1.25.0\n' \
    "$p" > "$root/$p/pubspec.yaml"
  printf 'int add(int a, int b) => a + b;\n' > "$root/$p/lib/$p.dart"
  printf 'import "package:%s/%s.dart";\nimport "package:test/test.dart";\n\nvoid main() {\n  test("intentionally fails", () => fail("boom"));\n}\n' \
    "$p" "$p" > "$root/$p/test/${p}_test.dart"
  echo 100 > "$root/$p/coverage-floor.txt"
}

fail=0

# check <name> <expected_rc> <output-file> <needle-or-empty>
check() {
  local name="$1" want="$2" out="$3" needle="$4" got
  got="$(cat "$out.rc" 2>/dev/null || echo ERR)"
  if [ "$got" = "$want" ] && { [ -z "$needle" ] || grep -q -- "$needle" "$out"; }; then
    printf 'PASS: %s\n' "$name"
  else
    printf 'FAIL: %s (expected rc=%s, got %s; needle %q)\n' \
      "$name" "$want" "$got" "$needle"
    fail=1
  fi
}

# mini-root: the gate under test plus one tiny short package
mkdir -p "$WORK/scripts"
cp "$SCRIPT" "$WORK/scripts/check_coverage.sh"
mkpkg zorphy "$WORK"
( cd "$WORK/zorphy" && dart pub get >/dev/null 2>&1 )

# run <outfile> <min> <ENV assignments...>
run() {
  local out="$1" min="$2"; shift 2
  set +e
  # Unset any inherited ZCI_OFF_PLATFORM before applying this scenario's
  # assignments, so B/D stay on-platform unless the scenario overrides it.
  # A/C/E pass ZCI_OFF_PLATFORM=macos explicitly and keep it.
  env -u ZCI_OFF_PLATFORM "$@" bash "$WORK/scripts/check_coverage.sh" --min "$min" > "$out" 2>&1
  echo $? > "$out.rc"
  set -e
}

# A: off-platform + short -> platform-inconclusive, exit 0, explicit message
run "$WORK/a.out" 100 ZORPHY_COVERAGE_PACKAGE=zorphy ZCI_OFF_PLATFORM=macos
check "off-platform floor shortfall is inconclusive (exit 0)" 0 "$WORK/a.out" "INCONCLUSIVE"
if grep -q 'zci-off-platform-inconclusive' "$WORK/a.out"; then
  echo "  (engine marker present in output)"
else
  echo "FAIL: engine off-platform marker missing from output"; fail=1
fi

# B: on-platform + short (no marker) -> real failure, exit 1
run "$WORK/b.out" 100 ZORPHY_COVERAGE_PACKAGE=zorphy
check "on-platform floor shortfall still fails (exit 1)" 1 "$WORK/b.out" ""

# C: off-platform but floor met (min 40, actual 50%) -> pass, exit 0, and no
# false "inconclusive" (a passing run must not be reported as inconclusive)
run "$WORK/c.out" 40 ZORPHY_COVERAGE_PACKAGE=zorphy ZCI_OFF_PLATFORM=macos
check "off-platform but floor met passes (exit 0)" 0 "$WORK/c.out" ""
if grep -q -e 'zci-off-platform-inconclusive' -e 'COVERAGE INCONCLUSIVE' "$WORK/c.out"; then
  echo "FAIL: false inconclusive on a passing off-platform run"; fail=1
else
  echo "PASS: no false inconclusive when the floor is met"
fi

# D: on-platform but floor met (min 40, actual 50%) -> the normal green path
# still exits 0 with no inconclusive (the common case is untouched)
run "$WORK/d.out" 40 ZORPHY_COVERAGE_PACKAGE=zorphy
check "on-platform floor met passes (exit 0)" 0 "$WORK/d.out" ""
if grep -q -e 'zci-off-platform-inconclusive' -e 'COVERAGE INCONCLUSIVE' "$WORK/d.out"; then
  echo "FAIL: false inconclusive on an on-platform pass"; fail=1
else
  echo "PASS: on-platform pass is not mislabeled inconclusive"
fi

# E: off-platform + RED suite -> must still FAIL (exit 1), never masked as
# inconclusive. A red suite is exit 3 with no floor marker; the fix must not
# treat it as platform calibration.
mkredpkg zorphy_red "$WORK"
( cd "$WORK/zorphy_red" && dart pub get >/dev/null 2>&1 )
run "$WORK/e.out" 100 ZORPHY_COVERAGE_PACKAGE=zorphy_red ZCI_OFF_PLATFORM=macos
check "off-platform red suite still fails (exit 1)" 1 "$WORK/e.out" ""

exit "$fail"