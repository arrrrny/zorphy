#!/usr/bin/env bash
# test_slices.sh - run a wide `dart test` selection as bounded slices.
#
# Why (issue #1288): one 12-file `dart test -j 2` slice was killed at the agent
# harness's 600s step cap on a shared host, while every file passed in a
# narrower invocation. The cap belongs to the harness, not this repository, so
# the durable in-repo rule is to never hand one command a wide slice: group
# the requested tests by area, chunk each group, and run every chunk as its
# own `dart test` call.
#
# Usage:
#   scripts/test_slices.sh [options] [--] <test path>...
#
# Options:
#   --max-files <n>  maximum test files per `dart test` invocation (default 6)
#   --package <dir>  package to run in, relative to the monorepo root
#                    (default zorphy)
#   --dry-run        print every slice, run nothing
#   --keep-going     run every slice even after one fails
#   -h, --help       this text
#
# A path is a `*_test.dart` file or a directory (expanded recursively to every
# `*_test.dart` below it). Paths are resolved from the package directory, the
# same place `dart test` runs. Files are grouped by their top-level test area
# (`test/<area>/...`; files directly under test/ form the `test` group) and a
# group wider than --max-files is chunked in sorted order. The script stops at
# the first failing slice (its exit code) unless --keep-going is given.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE="zorphy"
MAX_FILES=6
DRY_RUN=0
KEEP_GOING=0

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

die() { echo "test_slices: $*" >&2; exit 2; }

while [ $# -gt 0 ]; do
    case "$1" in
        --max-files)
            [ $# -ge 2 ] || die "--max-files needs a value"
            MAX_FILES="$2"; shift 2 ;;
        --max-files=*) MAX_FILES="${1#*=}"; shift ;;
        --package)
            [ $# -ge 2 ] || die "--package needs a value"
            PACKAGE="$2"; shift 2 ;;
        --package=*) PACKAGE="${1#*=}"; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        --keep-going) KEEP_GOING=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; break ;;
        -*) die "unknown option: $1" ;;
        *) break ;;
    esac
done

[ $# -gt 0 ] || die "no test paths given"
case "$MAX_FILES" in
    ''|*[!0-9]*) die "--max-files must be a positive integer (got: $MAX_FILES)" ;;
esac
[ "$MAX_FILES" -gt 0 ] || die "--max-files must be a positive integer (got: $MAX_FILES)"

PKG_DIR="$ROOT_DIR/$PACKAGE"
[ -d "$PKG_DIR" ] || die "no package at $PKG_DIR"

# Expand every argument to a package-relative test file path. Each path is
# canonicalized first (`./test/x`, `test/../test/x` and `test/x` are one file),
# so containment, deduplication and area grouping all see one spelling.
PKG_DIR="$(cd "$PKG_DIR" && pwd -P)"
files=()
for path in "$@"; do
    case "$path" in
        /*) abs="$path" ;;
        *)  abs="$PKG_DIR/$path" ;;
    esac
    if [ -d "$abs" ]; then
        abs="$(cd "$abs" && pwd -P)" || die "cannot resolve directory: $path"
    elif [ -f "$abs" ]; then
        abs="$(cd "$(dirname "$abs")" && pwd -P)/$(basename "$abs")" \
            || die "cannot resolve file: $path"
    else
        die "no such test path in $PACKAGE: $path"
    fi
    case "$abs" in
        "$PKG_DIR"|"$PKG_DIR"/*) ;;
        *) die "outside the package: $path" ;;
    esac
    if [ -d "$abs" ]; then
        if ! found_list="$(find "$abs" -type f -name '*_test.dart' | LC_ALL=C sort)"; then
            die "failed to list test files under: $path"
        fi
        while IFS= read -r found; do
            [ -n "$found" ] && files+=("${found#"$PKG_DIR"/}")
        done <<< "$found_list"
    elif [ -f "$abs" ]; then
        case "$abs" in
            *_test.dart) ;;
            *) die "not a *_test.dart file: $path" ;;
        esac
        files+=("${abs#"$PKG_DIR"/}")
    fi
done

# Sorted, de-duplicated (a file named twice, or a file also inside a dir).
sorted_files=()
if [ "${#files[@]}" -gt 0 ]; then
    if ! sorted_list="$(printf '%s\n' "${files[@]}" | LC_ALL=C sort -u)"; then
        die "failed to sort the expanded test files"
    fi
    while IFS= read -r f; do
        [ -n "$f" ] && sorted_files+=("$f")
    done <<< "$sorted_list"
fi
[ "${#sorted_files[@]}" -gt 0 ] || die "no *_test.dart matched the given paths"

area_of() { # test/parser/x_test.dart -> parser ; test/x_test.dart -> test
    case "$1" in
        test/*/*) local rest="${1#test/}"; printf '%s' "${rest%%/*}" ;;
        test/*) printf 'test' ;;
        *) printf 'other' ;;
    esac
}

status=0
slice=()
current_area=''

flush() {
    [ "${#slice[@]}" -gt 0 ] || return 0
    printf '== dart test -j 2 %s\n' "${slice[*]}"
    if [ "$DRY_RUN" -eq 0 ]; then
        local rc=0
        ( cd "$PKG_DIR" && dart test -j 2 "${slice[@]}" ) || rc=$?
        if [ "$rc" -ne 0 ]; then
            status="$rc"
            if [ "$KEEP_GOING" -eq 0 ]; then
                exit "$rc"
            fi
        fi
    fi
    slice=()
}

for f in "${sorted_files[@]}"; do
    area="$(area_of "$f")"
    if [ "$area" != "$current_area" ] || [ "${#slice[@]}" -ge "$MAX_FILES" ]; then
        flush
        current_area="$area"
    fi
    slice+=("$f")
done
flush

exit "$status"
