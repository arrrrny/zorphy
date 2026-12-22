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
# so the one line this adapter adds to core's shape is PACKAGE below: `zorphy/`
# is measured, from the monorepo root, with the floor read from
# `zorphy/coverage-floor.txt`.
#
# Usage:
#   bash scripts/check_coverage.sh [--min <percent>] [--lcov <path>]
#
# `--min` defaults to 100. The committed floor is `zorphy/coverage-floor.txt`;
# CI reads it — `bash scripts/check_coverage.sh --min "$(cat
# coverage-floor.txt)"` from `zorphy/` — and
# `zorphy/test/release/coverage_floor_ratchet_test.dart` is the ratchet that
# keeps that number from going down.
#
# Exit codes: 0 pass (or nothing to cover yet), 1 below --min, 2 usage, 3 the
# suite itself failed red.
#
# Where the engine comes from, in order:
#   1. $ZURAFFA_CI_PACKAGE        — an explicit checkout
#   2. a sibling ../zuraffa_ci    — the usual development layout
#   3. the published package      — `dart pub global activate` once, then run
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.0.0}"

# The measured package. `zorphy/` is the runtime — the one package in this
# monorepo whose `lib/` carries hand-written behaviour. `zorphy_annotation`
# declares annotations and `zorphy_migrator` ships a CLI; either can be measured
# by the same adapter with ZORPHY_COVERAGE_PACKAGE=<dir>, and giving it its own
# floor is then a one-line change plus a `coverage-floor.txt`.
PACKAGE="${ZORPHY_COVERAGE_PACKAGE:-zorphy}"
MEASURED_DIR="$ROOT_DIR/$PACKAGE"

MIN=100
LCOV="coverage/lcov.info"
while [ $# -gt 0 ]; do
    case "$1" in
        --min)
            [ $# -ge 2 ] || { echo "check_coverage: --min needs a value" >&2; exit 2; }
            MIN="$2"; shift 2 ;;
        --lcov)
            [ $# -ge 2 ] || { echo "check_coverage: --lcov needs a value" >&2; exit 2; }
            LCOV="$2"; shift 2 ;;
        -h|--help) sed -n '2,43p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "check_coverage: unknown argument: $1" >&2; exit 2 ;;
    esac
done

command -v dart >/dev/null 2>&1 || { echo "check_coverage: dart is required" >&2; exit 2; }
[ -f "$MEASURED_DIR/pubspec.yaml" ] || {
    echo "check_coverage: no package at $MEASURED_DIR" >&2
    echo "check_coverage: this adapter measures one package of the monorepo" >&2
    exit 2
}

args=(coverage --min "$MIN" --lcov "$LCOV")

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
    cd "$PACKAGE_DIR"
    # Absolute from here on: the measured package is entered below, and a
    # relative checkout path would then resolve against the wrong directory.
    PACKAGE_DIR="$PWD"
    # Name the revision being run. The ceiling keeps `git rev-parse` inside the
    # package: without it a package that is not its own checkout reports the
    # consumer's HEAD.
    echo "check_coverage: zuraffa_ci $(GIT_CEILING_DIRECTORIES="$PWD/.." git rev-parse --short HEAD 2>/dev/null || echo unknown)" >&2
    # The sibling's entrypoint is addressed by path: its own package config
    # resolves there, while `dart run zuraffa_ci:zci` would resolve from the
    # measured package, which does not depend on zuraffa_ci.
    cd "$MEASURED_DIR"
    exec dart run "$PACKAGE_DIR/bin/zci.dart" "${args[@]}"
fi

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
                # Same band and no prerelease: only the patch can still fall
                # below the pin's floor.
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

cd "$MEASURED_DIR"
exec dart pub global run zuraffa_ci:zci "${args[@]}"
