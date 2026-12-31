#!/usr/bin/env bash
# check_coverage.sh — the line-coverage gate, through `zuraffa_ci`.
#
# The gate itself lives in `zuraffa_ci` (`zci coverage`): one published
# implementation, a one-line adapter per repository. This file is that adapter —
# and this repository had no coverage tooling at all, so it is also the whole of
# what was added locally. Nothing here measures anything: it hands off.
#
# What the engine does, i.e. what used to be ~120 lines in `zuraffa_core`:
#
#   * it runs the suite with coverage collection and formats the report to lcov;
#   * it measures ONLY this package's own `lib/` — the lcov also carries every
#     transitive dependency (pub-cache) and the test files themselves, and
#     summing those measures nothing;
#   * it closes the completeness hole: `dart test --coverage` records only the
#     files that were COMPILED, so a lib source no test imports is absent from
#     the report and would pass vacuously. A throwaway bootstrap test importing
#     every non-generated, non-`part of` lib source joins the same run. It lives
#     in a temp directory, never in this checkout — and the tree is
#     byte-identical afterwards;
#   * it names every uncovered line, and treats a red suite as no verdict at all.
#
# `zci coverage` measures the package it is STARTED in, and this is a monorepo,
# so the one line this adapter adds to core's shape is the PACKAGE list: by
# default ALL THREE packages are measured (zorphy, zorphy_annotation,
# zorphy_migrator), each with its own floor from its coverage-floor.txt (100
# when absent). Previously only `zorphy/` was measured — the annotation and
# migrator packages were skipped (issue #1463 finding 8). `ZORPHY_COVERAGE_PACKAGE`
# still measures a single package (backward compatible).
#
# Usage:
#   bash scripts/check_coverage.sh [--min <percent>] [--lcov <path>]
#
# With no --min, each package's floor comes from its own coverage-floor.txt
# (default 100). `--min` overrides every package's floor (escape hatch; the
# committed floors are the ratchet — see coverage_floor_ratchet_test.dart,
# which keeps zorphy's number from going down).
#
# Exit codes: 0 pass (or nothing to cover yet, or platform-inconclusive), 1
# below a floor or a red suite, 2 usage, 3 the suite itself failed red.
#
# An off-platform floor shortfall is NOT a red: when the host OS differs from the
# job's `runs-on`, the Linux-calibrated floor is measured on the foreign OS and
# the engine prints `zci-off-platform-inconclusive` and exits 1 for that package
# (zuraffa_ci#68). The gate reports that as platform-inconclusive (exit 0 with
# an explicit message) instead of failing — issue #1686. Any other non-zero
# (exit 1 without the marker = a real on-platform shortfall, or exit 3 = a red
# suite) still fails.
#
# Where the engine comes from, in order:
#   1. $ZURAFFA_CI_PACKAGE        — an explicit checkout
#   2. a sibling ../zuraffa_ci    — the usual development layout
#   3. the published package      — `dart pub global activate` once, then run
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.5.7}"

# The measured packages. `zorphy/` is the runtime; `zorphy_annotation` declares
# annotations and `zorphy_migrator` ships a CLI — all three are gated now.
PACKAGES=()
if [ -n "${ZORPHY_COVERAGE_PACKAGE:-}" ]; then
    PACKAGES=("$ZORPHY_COVERAGE_PACKAGE")
else
    PACKAGES=(zorphy zorphy_annotation zorphy_migrator)
fi

MIN=""
LCOV_BASE="coverage/lcov.info"
while [ $# -gt 0 ]; do
    case "$1" in
        --min)
            [ $# -ge 2 ] || { echo "check_coverage: --min needs a value" >&2; exit 2; }
            MIN="$2"; shift 2 ;;
        --lcov)
            [ $# -ge 2 ] || { echo "check_coverage: --lcov needs a value" >&2; exit 2; }
            LCOV_BASE="$2"; shift 2 ;;
        -h|--help) sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "check_coverage: unknown argument '$1'" >&2; exit 2 ;;
    esac
done

command -v dart >/dev/null 2>&1 || { echo "check_coverage: dart is required" >&2; exit 2; }
for pkg in "${PACKAGES[@]}"; do
    [ -f "$ROOT_DIR/$pkg/pubspec.yaml" ] || {
        echo "check_coverage: no package at $ROOT_DIR/$pkg" >&2
        exit 2
    }
done

# Resolve the engine once (checkout or published) and ensure the pinned version
# is available, the same way the single-package path did.
PACKAGE_DIR=""
if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
    PACKAGE_DIR="$ZURAFFA_CI_PACKAGE"
elif [ -f "$ROOT_DIR/../zuraffa_ci/pubspec.yaml" ]; then
    PACKAGE_DIR="$ROOT_DIR/../zuraffa_ci"
fi

if [ -n "$PACKAGE_DIR" ]; then
    if [ ! -f "$PACKAGE_DIR/pubspec.yaml" ]; then
        echo "check_coverage: no zuraffa_ci at $PACKAGE_DIR" >&2
        echo "check_coverage: unset ZURAFFA_CI_PACKAGE or point it at a checkout" >&2
        exit 2
    fi
    echo "check_coverage: zuraffa_ci $(GIT_CEILING_DIRECTORIES="$PACKAGE_DIR/.." git rev-parse --short HEAD 2>/dev/null || echo unknown)" >&2
    ZCI_CMD=(dart run "$PACKAGE_DIR/bin/zci.dart")
else
    # The pin is a caret range or an exact version, and a major.minor band match
    # alone is not satisfaction: ^0.5.1 rejects an installed 0.5.0, an exact 0.5.1
    # rejects 0.5.2, and ^0.5.0 does not imply a 0.5.0-dev.1 prerelease. zuraffa_ci
    # 0.5.0 has no `version --satisfies` to ask, so reuse an installed version only
    # when the complete constraint provably admits it, and reactivate otherwise (an
    # already-installed 1.4.0 must not shadow the pin).
    pin_floor="${CI_VERSION#^}"; pin_band="${pin_floor%.*}"; pin_patch="${pin_floor##*.}"
    activated="$(dart pub global list 2>/dev/null | awk '$1=="zuraffa_ci"{print $2; exit}')"
    reuse=0
    case "$activated" in
        "$pin_floor") reuse=1 ;;
        "$pin_band".*)
            case "$CI_VERSION:$activated" in
                \^*:*-*) ;;  # a range never implies a prerelease
                \^*:*)
                    act_patch="${activated#"$pin_band".}"; act_patch="${act_patch%%.*}"
                    case "$pin_patch$act_patch" in
                        ''|*[!0-9]*) ;;  # not plain numbers: cannot prove it
                        *) if [ "$act_patch" -ge "$pin_patch" ]; then reuse=1; fi ;;
                    esac ;;
            esac ;;
    esac
    if [ "$reuse" -eq 0 ]; then
        echo "check_coverage: activating zuraffa_ci $CI_VERSION (found ${activated:-none})" >&2
        dart pub global activate zuraffa_ci "$CI_VERSION"
    fi
    ZCI_CMD=(dart pub global run zuraffa_ci:zci)
fi

mkdir -p coverage
fail=0
inconclusive=0
off_platform_marker='zci-off-platform-inconclusive'
out_file="$(mktemp)"
trap 'rm -f "$out_file"' EXIT
for pkg in "${PACKAGES[@]}"; do
    if [ -n "$MIN" ]; then
        pkg_min="$MIN"
    elif [ -f "$ROOT_DIR/$pkg/coverage-floor.txt" ]; then
        pkg_min="$(cat "$ROOT_DIR/$pkg/coverage-floor.txt")"
    else
        pkg_min=100
    fi
    # Per-package lcov so the reports do not overwrite each other; the engine
    # measures only the package it is started in.
    lcov="$LCOV_BASE"
    case "$LCOV_BASE" in
        *"%"*) lcov="${LCOV_BASE/%\%/$pkg}" ;;
        *) lcov="coverage/${pkg}-lcov.info" ;;
    esac
    echo "check_coverage: measuring $pkg (floor ${pkg_min}%)" >&2
    # Stream the engine output live — the engine watchdog must see it, and a
    # buffered long suite would look hung — while keeping it for the marker
    # check below.
    set +e
    ( cd "$ROOT_DIR/$pkg" && "${ZCI_CMD[@]}" coverage --min "$pkg_min" --lcov "$lcov" ) 2>&1 | tee "$out_file"
    ps=("${PIPESTATUS[@]}")
    set -e
    rc="${ps[0]}"
    tee_rc="${ps[1]}"
    if [ "$tee_rc" -ne 0 ]; then
        # The capture stream failed; the engine's verdict cannot be trusted
        # (the marker check reads the capture), so fail closed.
        fail=1
    elif [ "$rc" -eq 0 ]; then
        continue
    elif [ "$rc" -eq 1 ] && grep -q -- "$off_platform_marker" "$out_file"; then
        # Off-platform-calibrated floor shortfall: platform-inconclusive, not a
        # red. The floor was calibrated for another OS, so this is not a source
        # failure (zuraffa_ci#68, issue #1686).
        inconclusive=1
        echo "check_coverage: $pkg: platform-inconclusive — off-platform floor shortfall (calibrated for another OS), not a source failure" >&2
    else
        # Real on-platform floor shortfall (exit 1, no marker) or a red suite
        # (exit 3): fail closed.
        fail=1
    fi
done

if [ "$fail" -ne 0 ]; then
    exit 1
fi
if [ "$inconclusive" -ne 0 ]; then
    echo "check_coverage: COVERAGE INCONCLUSIVE — every shortfall is an off-platform floor calibration; the Linux-calibrated floor was not verified on this host" >&2
    exit 0
fi
exit 0