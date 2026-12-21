#!/usr/bin/env bash
# Run this repository's CI locally, through the `zuraffa_ci` package.
#
# The model — workflow parsing, expression expansion, the job graph, verdicts,
# the merge worktree — lives in `zuraffa_ci`, so the four repositories cannot
# drift into four forked simulators. This file is the adapter: it finds the
# engine, names this repository as the target, and passes the flags through.
#
# Usage:
#   scripts/local_ci.sh                  every job of the pull_request workflow
#   scripts/local_ci.sh --plan           the plan with cost hints, run nothing
#   scripts/local_ci.sh --list           workflows, triggers and jobs in this repo
#   scripts/local_ci.sh --job <id>       one job (repeatable, comma-separated)
#   scripts/local_ci.sh --event push     simulate the push-triggered workflows
#   scripts/local_ci.sh --keep-going     do not stop at the first failing job
#   scripts/local_ci.sh --merge-with origin/master
#                                        grade the MERGE result in a throwaway
#                                        worktree (the tree CI actually grades)
#   scripts/local_ci.sh --mutation       the whole mutation chain, graded: the
#                                        scope decision, the partition, every
#                                        slice, and the aggregate (hours)
#   scripts/local_ci.sh --include-mutation
#                                        the same chain inside the full run
#   scripts/local_ci.sh --diff-only      grade only the pushed range instead of
#                                        the whole scope a PR run judges
#   scripts/local_ci.sh --step-timeout 30m
#                                        override the 90m per-step ceiling this
#                                        adapter sets by default (issue #1218;
#                                        the engine default is 45m)
#   scripts/local_ci.sh --json           machine-readable report
#
# `--plan` and `--dry-run` are the same thing. `--repo` is this repository.
#
# What it does not reproduce, and says so per job instead of guessing:
#   * a `uses:` step other than checkout / setup-dart is a note, and the job is
#     PARTIAL — never PASS;
#   * `${{ github.event.* }}`, `${{ secrets.* }}`, `${{ steps.*.outputs.* }}`
#     skip that step with the expression named in the reason. There is no
#     LOCAL_CI_SECRET_* support yet: a step that needs a real secret reports
#     PARTIAL rather than running with a guessed value;
#   * jobs run sequentially, and matrix `include` / `exclude` are not expanded.
#
# Where the engine comes from, in order:
#   1. $ZURAFFA_CI_PACKAGE            — an explicit checkout
#   2. a sibling `../zuraffa_ci`      — the usual development layout
#   3. the published package          — `dart pub global activate` once, then
#      `dart pub global run`. Pin it with a caret $ZURAFFA_CI_VERSION
#      (default ^0.3.0).
#
# The third path is what makes a fresh clone work: no sibling checkout, no
# dependency in this repository's pubspec, one activation per machine.

# The overall gate budget gate-run.sh (forklift) enforces around this script.
# The full suite had only reached job 12/21 after 90 minutes of advancing CPU,
# no hang, when the 5400s fallback killed it (issue #1234): declare 10800s so
# one run can certify the suite.
# gate-timeout: 10800

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.0.0}"

# The full zorphy suite under coverage runs well past the engine's 45-minute
# per-step default on a loaded host: it was SIGTERM'd at 2700s after 45m of
# advancing CPU, no hang (issue #1218). Raise the hard ceiling to 90m for the
# workflow gate. An explicit --step-timeout/--timeout from the caller wins.
# Every invocation reaches the engine's main parser: it dispatches a
# subcommand only when that is argv[1], and this adapter always passes
# --repo first.
timeout_set=0
expect_value=0
for arg in "$@"; do
    if [ "$expect_value" -eq 1 ]; then
        expect_value=0
        continue
    fi
    case "$arg" in
        --step-timeout|--step-timeout=*|--timeout|--timeout=*) timeout_set=1 ;;
        # Options that take a value: the next token is that value, even when
        # it looks like a flag. Keep in step with zuraffa_ci's top-level
        # parser (lib/src/cli/options.dart).
        --repo|-r|--workflow|--job|-j|--base|--head|--before|--merge-with|--event|--progress|--progress-file|--parallel|--jobs|--test-concurrency|--test-timeout|--idle-timeout|--min-free-mb) expect_value=1 ;;
    esac
done
if [ "$timeout_set" -eq 0 ]; then
    set -- "$@" --step-timeout 90m
fi

# The docs build is graded only where this host can build it (issue #1246).
# `actions/setup-node` cannot install a Node locally - the engine only probes
# that `node` exists - so the host's Node decides the Astro build, and Astro
# refuses to start below the engine `website/package.json` declares. That made
# the docs `build` job always red on an older host and every merge gate pay a
# full run to classify a host fact. Report it INCONCLUSIVE-OFF-HOST and leave
# `docs-build.yml` out of the plan: the same non-blocking shape the engine
# gives a `macos-*` job on a Linux host. An explicit --workflow/--job, a
# listing (--list/--help) or a subcommand-shaped first argument keeps the
# pre-#1246 behavior - the caller asked for that job or that report.
version_ge() { # $1 >= $2, as dotted numeric versions; missing parts are 0
    local i have want
    for i in 1 2 3; do
        have="$(printf '%s' "$1" | cut -d. -f"$i")"
        have="${have%%[!0-9]*}"; have="${have:-0}"
        want="$(printf '%s' "$2" | cut -d. -f"$i")"
        want="${want%%[!0-9]*}"; want="${want:-0}"
        [ "$have" -gt "$want" ] && return 0
        [ "$have" -lt "$want" ] && return 1
    done
    return 0
}

range_upper() { # the exclusive upper bound of a "^X"/"~X" range; empty = none
    local range="$1" rest major minor patch has_minor=0 has_patch=0
    case "$range" in
        '^'*|'~'*) rest="${range:1}" ;;
        *) return 0 ;;
    esac
    major="${rest%%.*}"
    if [ "$major" != "$rest" ]; then
        rest="${rest#*.}"
        minor="${rest%%.*}"
        has_minor=1
        if [ "$minor" != "$rest" ]; then
            patch="${rest#*.}"
            has_patch=1
        fi
    fi
    major="${major%%[!0-9]*}"; major="${major:-0}"
    minor="${minor%%[!0-9]*}"; minor="${minor:-0}"
    patch="${patch%%[!0-9]*}"; patch="${patch:-0}"
    if [ "${range%"${range#?}"}" = '^' ]; then
        # npm caret: ^1.2.3 < 2.0.0, ^0.2.3 < 0.3.0, ^0.0.3 < 0.0.4,
        # ^0.0 < 0.1.0, ^0 < 1.0.0
        if [ "$major" -gt 0 ] || [ "$has_minor" -eq 0 ]; then
            printf '%s.0.0\n' "$((major + 1))"
        elif [ "$minor" -gt 0 ] || [ "$has_patch" -eq 0 ]; then
            printf '0.%s.0\n' "$((minor + 1))"
        else
            printf '0.0.%s\n' "$((patch + 1))"
        fi
    elif [ "$has_minor" -eq 0 ]; then
        # npm tilde: ~1 < 2.0.0, ~1.2.3 < 1.3.0
        printf '%s.0.0\n' "$((major + 1))"
    else
        printf '%s.%s.0\n' "$major" "$((minor + 1))"
    fi
}

docs_build_off_host() { # 0 = leave docs-build.yml out (prints why on stderr)
    local arg range floor have upper
    for arg in "$@"; do
        case "$arg" in
            --workflow|--workflow=*|--job|--job=*|-j|-j*) return 1 ;;
            --list|--help|-h) return 1 ;;
        esac
    done
    if [ "$#" -gt 0 ]; then
        case "$1" in
            -*) ;;
            *) return 1 ;;
        esac
    fi
    [ -f "$ROOT_DIR/website/package.json" ] || return 1
    [ -f "$ROOT_DIR/.github/workflows/docs-build.yml" ] || return 1
    # Anchor on the `engines` object: a devDependency literally named `node`
    # declared before it must not become the floor.
    range="$(sed -n '/"engines"[[:space:]]*:/,/}/p' "$ROOT_DIR/website/package.json" \
        | sed -n 's/.*"node"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1)"
    # Only a range whose floor is its first version is judged: ">=X", "^X",
    # "~X" or a bare "X". A disjunction ("<X", "*", "||") is not decidable
    # this cheaply, so the job runs as before; "^X" and "~X" also carry an
    # exclusive upper bound, checked below the way npm semver reads it.
    case "$range" in
        '>='*|'^'*|'~'*|[0-9]*) ;;
        *) return 1 ;;
    esac
    [[ "$range" =~ ([0-9]+(\.[0-9]+)*) ]] || return 1
    floor="${BASH_REMATCH[1]}"
    upper="$(range_upper "$range")"
    if ! command -v node >/dev/null 2>&1; then
        printf '[local_ci] INCONCLUSIVE-OFF-HOST: docs build (docs-build.yml) not graded: no `node` on PATH; website declares engines.node "%s"\n' "$range" >&2
        return 0
    fi
    have="$(node --version 2>/dev/null)" || have=""
    have="${have#v}"
    [[ "$have" =~ ([0-9]+(\.[0-9]+)*) ]] || return 1
    have="${BASH_REMATCH[1]}"
    if version_ge "$have" "$floor" && { [ -z "$upper" ] || ! version_ge "$have" "$upper"; }; then
        return 1
    fi
    printf '[local_ci] INCONCLUSIVE-OFF-HOST: docs build (docs-build.yml) not graded: host node v%s does not satisfy website engines.node "%s"\n' "$have" "$range" >&2
    return 0
}

if docs_build_off_host "$@"; then
    docs_workflows=()
    for workflow_file in "$ROOT_DIR"/.github/workflows/*.yml "$ROOT_DIR"/.github/workflows/*.yaml; do
        [ -f "$workflow_file" ] || continue
        [ "$(basename "$workflow_file")" = docs-build.yml ] && continue
        docs_workflows+=(--workflow "$(basename "$workflow_file")")
    done
    if [ "${#docs_workflows[@]}" -eq 0 ]; then
        echo '[local_ci] INCONCLUSIVE-OFF-HOST: no other workflow to grade' >&2
        exit 3
    fi
    set -- "$@" "${docs_workflows[@]}"
fi

# 1. explicit checkout, 2. the development sibling.
PACKAGE_DIR=""
if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
    PACKAGE_DIR="$ZURAFFA_CI_PACKAGE"
elif [ -f "$ROOT_DIR/../zuraffa_ci/pubspec.yaml" ]; then
    PACKAGE_DIR="$ROOT_DIR/../zuraffa_ci"
fi

if [ -n "$PACKAGE_DIR" ]; then
    if [ ! -f "$PACKAGE_DIR/pubspec.yaml" ]; then
        echo "local_ci: no zuraffa_ci at $PACKAGE_DIR" >&2
        echo "local_ci: unset ZURAFFA_CI_PACKAGE or point it at a checkout" >&2
        exit 2
    fi
    cd "$PACKAGE_DIR"
    exec dart run zuraffa_ci:local_ci --repo "$ROOT_DIR" "$@"
fi

# `dart pub global activate` below accepts the whole pub constraint grammar,
# but `satisfies()` can only judge a caret pin. Any other value would reach its
# arithmetic, print `integer expression expected`, abort the enclosing `if` -
# and so silently keep a stale activation instead of deciding (#921). The
# guard sits here, after the checkout paths, because only this path reads the
# pin; a local checkout ignores it.
if ! printf '%s' "$CI_VERSION" | grep -Eq '^\^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'; then
    echo "local_ci: ZURAFFA_CI_VERSION must be a caret pin like ^0.3.0 (got: $CI_VERSION)" >&2
    exit 2
fi

# 3. the published package. Activate once (the same remedy the fleet applies to
# the `zorphy` CLI), then run it; nothing is added to this repository.
#
# `dart pub global activate` accepts the whole pub constraint grammar, but the
# satisfies() check below parses only ^X.Y.Z. Any other shape (>=0.2.0, 0.2.x,
# any) would make its arithmetic abort the enclosing `if` and silently keep a
# stale activation, so reject the pin here, loudly. The check lives on this
# path only: a checkout-based run never reads the pin. The anchored [[ =~ ]]
# matches the WHOLE value, so a multiline pin (^0.3.0\nany) is rejected too.
if ! [[ "$CI_VERSION" =~ ^\^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "local_ci: ZURAFFA_CI_VERSION must be a caret pin like ^0.3.0 (got: $CI_VERSION)" >&2
    exit 2
fi

# The activation is checked against $CI_VERSION rather than merely for presence.
# A machine that once activated an older release would otherwise keep running
# that release forever - `--help` succeeds, so nothing re-activates - and the
# fleet splits into engines that disagree about what CI means.
ge() { # $1 >= $2, as major.minor.patch
    local want_i have_i
    for i in 1 2 3; do
        have_i="$(printf '%s' "$1" | cut -d. -f"$i")"
        want_i="$(printf '%s' "$2" | cut -d. -f"$i")"
        have_i="${have_i%%[!0-9]*}"; have_i="${have_i:-0}"
        want_i="${want_i%%[!0-9]*}"; want_i="${want_i:-0}"
        [ "$have_i" -gt "$want_i" ] && return 0
        [ "$have_i" -lt "$want_i" ] && return 1
    done
    return 0
}
satisfies() { # $1 = activated, $2 = the ^X.Y.Z requirement
    # A prerelease never satisfies a caret pin: pub_semver sorts 0.2.0-dev.1
    # BELOW 0.2.0, so ^0.2.0 does not allow it, while the numeric comparison
    # below would read it as 0.2.0 and keep it. Re-activating is always safe.
    case "$1" in *-*) return 1 ;; esac
    local want="${2#^}" w_major="${2#^}"
    w_major="${w_major%%.*}"
    local w_rest="${2#^}"; w_rest="${w_rest#*.}"
    local w_minor="${w_rest%%.*}"
    local w_patch="${w_rest#*.}"
    local upper
    ge "$1" "$want" || return 1
    # The upper bound is exclusive: ^0.2.0 means < 0.3.0, not <= 0.3.0.
    # For ^0.0.x pub_semver keeps only the patch line (^0.0.3 = >=0.0.3 <0.0.4),
    # so the minor bump used for ^0.x applies only from ^0.1.0 on.
    if [ "$w_major" -eq 0 ] && [ "$w_minor" -eq 0 ]; then
        upper="0.0.$((w_patch + 1))"
    elif [ "$w_major" -eq 0 ]; then
        upper="0.$((w_minor + 1)).0"
    else
        upper="$((w_major + 1)).0.0"
    fi
    ! ge "$1" "$upper"
}

runnable() { # the activation is present AND actually runs
    # A right-version activation can still be unusable (a --source path
    # activation whose checkout was deleted, a damaged cache entry). The
    # version check alone would keep it and the script would die at the exec.
    dart pub global run zuraffa_ci:local_ci --help >/dev/null 2>&1
}

activated="$(dart pub global list 2>/dev/null | awk '$1=="zuraffa_ci"{print $2; exit}')"
if [ -z "$activated" ] || ! satisfies "$activated" "$CI_VERSION" || ! runnable; then
    echo "local_ci: activating zuraffa_ci $CI_VERSION (had ${activated:-none})" >&2
    dart pub global activate zuraffa_ci "$CI_VERSION"
fi

cd "$ROOT_DIR"
exec dart pub global run zuraffa_ci:local_ci --repo "$ROOT_DIR" "$@"
