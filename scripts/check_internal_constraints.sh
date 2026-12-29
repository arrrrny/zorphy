#!/usr/bin/env bash
# check_internal_constraints.sh — pre-publish guard for the release gate.
#
# For each internal `zorphy_annotation` constraint (zorphy/ and
# zorphy_migrator/), verify that it NAMES THE RELEASE BEING CUT:
#
#   1. the constraint's numeric major.minor.patch base matches the release
#      version's base (a pin on another line can never admit the release);
#   2. the constraint's floor is not newer than the release version (a floor
#      above it is unsatisfiable until a later release exists); and
#   3. the constraint's floor is not older than the release version.
#
# (2) and (3) together mean the floor IS the release version: `^<version>`.
# That is the invariant the published artifact needs (issue #1226): zorphy's
# generator emits code that references annotation APIs introduced by the SAME
# synchronized release (`ZorphyWireCodecTable` / `ZorphyWireCodecEntry` in
# 3.10.0), so a lower floor lets a consumer resolve an annotation that cannot
# compile the generated code. The old rule required the pin to ADMIT the
# previously published annotation instead, which is exactly what let the stale
# floor ship.
#
# The constraint prefix is stripped BEFORE the base is extracted: a caret
# constraint such as `^3.0.0-dev.5` must read as base `3.0.0`, not fail the
# match against the bare `3.0.0`.
#
# The release version defaults to the checked-out `zorphy_annotation`
# version, so a bare `bash scripts/check_internal_constraints.sh` checks the
# release this tree is preparing.
#
# Usage: bash scripts/check_internal_constraints.sh [version-being-released]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${1:-}"

if [ -z "$VERSION" ]; then
    VERSION="$(awk '/^version:/ {print $2; exit}' "$ROOT_DIR/zorphy_annotation/pubspec.yaml")"
fi
if [ -z "$VERSION" ]; then
    echo "ERROR: no release version given and zorphy_annotation/pubspec.yaml declares none"
    exit 1
fi

# Strip any constraint operator (`^`, `>=`, `~`, ...) before reading a version.
strip_prefix() { printf '%s' "$1" | sed -E 's/^[^0-9]+//'; }

# Numeric major.minor.patch base of a version or constraint.
base() { strip_prefix "$1" | sed -E 's/^([0-9]+[.][0-9]+[.][0-9]+).*/\1/'; }

# Fixed-width (45-digit) sortable SemVer key so a string comparison is a
# correct numeric comparison without relying on GNU `sort -V` (macOS lacks it).
# Ordering: major.minor.patch, then PRE-RELEASE BELOW RELEASE, and within a
# pre-release dev/alpha/beta/rc/numeric in that order, then the numeric
# identifier. The previous key flattened the pre-release into a numeric 4th
# group, which inverted `3.0.0-dev.5 > 3.0.0` and equated `-dev.1` with
# `-rc.1`; this keeps release (rank 9) above every pre-release (ranks 0-4) and
# separates the pre-release kinds, so a floor can never compare inverted.
key() {
    local v="$1" core pre ckey rank num rest
    v="${v%%+*}"                      # drop build metadata
    if [[ "$v" == *-* ]]; then
        core="${v%%-*}"
        pre="${v#*-}"
    else
        core="$v"
        pre=""
    fi
    # numeric X.Y.Z core -> three zero-padded 9-digit groups (27 digits)
    ckey="$(printf '%s' "$core" | sed -E 's/^[^0-9]*//; s/[^0-9]+/ /g' \
        | awk '{ printf "%09d%09d%09d", $1+0, $2+0, $3+0 }')"
    if [ -z "$pre" ]; then
        # release: rank 9, above every pre-release
        printf '%s%09d%09d\n' "$ckey" 9 0
        return
    fi
    # pre-release: rank by kind, then the leading numeric identifier
    rank=4
    num=0
    case "$pre" in
        dev.*)    rank=0; num="${pre#dev.}";  num="${num%%.*}" ;;
        alpha.*)  rank=1; num="${pre#alpha.}"; num="${num%%.*}" ;;
        beta.*)   rank=2; num="${pre#beta.}";  num="${num%%.*}" ;;
        rc.*)     rank=3; num="${pre#rc.}";    num="${num%%.*}" ;;
        *)
            if [[ "$pre" =~ ^[0-9]+$ ]]; then
                rank=0; num="$pre"
            else
                rank=4; num=0
            fi
            ;;
    esac
    num="$(printf '%s' "$num" | tr -cd '0-9')"
    [ -z "$num" ] && num=0
    printf '%s%09d%09d\n' "$ckey" "$rank" "$num"
}

VERSION_BASE="$(base "$VERSION")"
VERSION_KEY="$(key "$VERSION")"

for pkg in zorphy zorphy_migrator; do
    constraint="$(awk '/^  zorphy_annotation:/ {print $2; exit}' \
        "$ROOT_DIR/$pkg/pubspec.yaml")"
    if [ -z "$constraint" ]; then
        echo "ERROR: $pkg/pubspec.yaml declares no zorphy_annotation constraint"
        exit 1
    fi
    constraint_version="$(strip_prefix "$constraint")"

    if [ "$(base "$constraint_version")" != "$VERSION_BASE" ]; then
        echo "ERROR: $pkg internal constraint $constraint is not on the release base line $VERSION_BASE"
        exit 1
    fi
    if [[ "$(key "$constraint_version")" > "$VERSION_KEY" ]]; then
        echo "ERROR: $pkg internal constraint $constraint is newer than the version being released $VERSION"
        exit 1
    fi
    if [[ "$(key "$constraint_version")" < "$VERSION_KEY" ]]; then
        echo "ERROR: $pkg internal constraint $constraint is older than the version being released $VERSION"
        exit 1
    fi
done

echo "OK: internal constraints name release $VERSION (base $VERSION_BASE)"
