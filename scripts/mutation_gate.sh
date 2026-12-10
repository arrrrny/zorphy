#!/usr/bin/env bash
# Thin adapter over the shared gate (`zuraffa_mutation_gate`).
#
# The model — scope parsing, shard partition and manifest emission, report
# grading, diff scoping — lives in the published package so `zorphy`,
# `zuraffa_core` and `zuraffa_codegen` cannot drift into three forked gates
# again. What remains here is this repository's *configuration*: which trees the
# gate protects, which proof-layer trees it exempts, where the manifest and the
# report pair live.
#
# Two namespaces, and they are not interchangeable:
#   * the manifest (`zorphy/mutation-scope.xml`) speaks the REPORT's namespace —
#     `mutation_test` writes each file's classname exactly as the manifest
#     spells it, so entries stay package-relative (`lib/src/...`) and are never
#     re-rooted;
#   * `--lib-path` / `--exclude` speak the DIFF's namespace — repo-relative, the
#     way git reports a changed path (`zorphy/lib/...`).
#
# Usage (unchanged for CI and the release tests):
#   scripts/mutation_gate.sh [--base <ref>] [--head <ref>] [--report <xml>]
#                            [--scope <xml>] [--lib-path <path>]...
#                            [--require-report] [--shard <i>/<n>]
#                            (`--shard` sweeps a slice for `--run` and
#                            planning; it cannot grade a report — grade the
#                            config the sweep wrote, via `--scope`. Gate 0.6.0.)
#                            [--emit-shard-config <i>/<n> <out>]
#                            [--emit-changed-config <out>]  (with --base/--head:
#                            the slice the pushed range touches, not the scope)
#   scripts/mutation_gate.sh --list-scope
#   ZORPHY_GATE_PACKAGE=zorphy_annotation scripts/mutation_gate.sh --list-scope
#     Point the gate at another package of the workspace. Each package owns its
#     own manifest and its own test command; what is shared is this adapter and
#     the `zuraffa_mutation_gate` engine. Defaults to `zorphy`.
#   scripts/mutation_gate.sh --measure-weights <table> --out <dir>
#     Census: sweep with a no-op test command and record each file's mutant
#     count. The table is the CI artifact the shards partition by.
#   scripts/mutation_gate.sh --run <config> --out <dir>
#     Sweep. A sweep writes mutants into the real sources, so it runs behind
#     `scripts/mutation_tree_guard.sh`: the swept paths must be clean before it
#     starts (`3` otherwise) and are restored after it, interrupted or not
#     (`4` if a path cannot be restored). Never leave a mutant in the tree —
#     a restarted sweep reads it as the ORIGINAL (issue #820).
#   scripts/mutation_gate.sh --weights <table> --emit-shard-plan <i>/<n>
#     Print shard `i` of `n` by measured mass (files + total), so a shard's
#     assignment is visible in the log instead of implied by arithmetic.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"

# Excluded BY DECLARATION — reported, never hidden. Exclusion is only for a file
# that cannot run inside a sweep at all; a file that sweeps slowly is backlog,
# not an exclusion, and a file that sweeps fine is swept.
#
# The nine below are the emission layer's process-spawning emitters: they drive
# `dart compile exe` / `build_runner` while emitting, so a sweep runs one mutant
# then never returns. Their deliberate-mutant procedure is recorded in
# specs/142-v3-0-0-refactor/tdd/verification.md.
#
# Precedent for removing one: `emission_name_helpers.dart` sat here until it was
# measured — 2 mutants, 0 survived, 2m37s — and promoted into
# `zorphy/mutation-scope.xml`. Probe a candidate with a one-file manifest before
# arguing about it: the exclusion is a measurement, not an opinion.
#
# The emission files `mutation-scope.xml` mutates (`wire_kind.dart`,
# `emitter.dart`, `emission_name_helpers.dart`, `polymorphic_patch_emitter.dart`)
# are NOT here: a change to them must fire the gate.
EXCLUDES=(
    'zorphy/lib/src/emission/archetype_composer.dart'
    'zorphy/lib/src/emission/boundary_codec_emitter.dart'
    'zorphy/lib/src/emission/entity_descriptor_generator.dart'
    'zorphy/lib/src/emission/entity_fields_generator.dart'
    'zorphy/lib/src/emission/json_pointer_emitter.dart'
    'zorphy/lib/src/emission/lens_emitter.dart'
    'zorphy/lib/src/emission/polymorphic_class_emitter.dart'
    'zorphy/lib/src/emission/polymorphic_matcher_emitter.dart'
    'zorphy/lib/src/emission/polymorphic_morphing_emitter.dart'
)

# The package this invocation grades. `zorphy`, `zorphy_annotation` and
# `zorphy_migrator` each own a manifest and a test command; the engine, the shard
# maths and the report grading are the shared package's.
PKG="${ZORPHY_GATE_PACKAGE:-zorphy}"

args=()
have_scope=0
have_lib=0
report=""
# The diff-namespace trees a sweep writes into, collected here because the
# tree guard needs the same list on its own command line (issue #820).
LIB_PATHS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --base|--head|--run|--weights|--measure-weights|--emit-shard-plan)
            args+=("$1" "$2"); shift 2 ;;
        --report)
            report="$2"; args+=(--report "$2"); shift 2 ;;
        --scope)
            args+=(--config "$2"); have_scope=1; shift 2 ;;
        --lib-path)
            LIB_PATHS+=("$2"); args+=(--lib-path "$2"); have_lib=1; shift 2 ;;
        --require-report|--list-scope)
            args+=("$1"); shift ;;
        --out)
            args+=(--out "$2"); shift 2 ;;
        --shard)
            args+=(--shard "$2"); shift 2 ;;
        --emit-shard-config)
            args+=(--emit-shard-config "$2" --emit-out "$3"); shift 3 ;;
        # The push half of the gate: write a manifest of just the scoped files
        # `--base`/`--head` touch, so a post-merge run costs the diff instead of
        # the whole scope. The path is the caller's (CI writes it beside the
        # manifest the sweep will then be handed).
        --emit-changed-config)
            args+=(--emit-changed-config "$2"); shift 2 ;;
        --command-timeout)
            # Bound each mutant's test command in the manifest this run emits, so a
            # machine sweeping several shards at once does not turn verdicts into
            # timeouts. Falls back to $MUTATION_COMMAND_TIMEOUT in the package.
            args+=(--command-timeout "$2"); shift 2 ;;
        *)
            echo "mutation_gate: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ "$have_scope" -eq 0 ] && args+=(--config "$PKG/mutation-scope.xml")
if [ "$have_lib" -eq 0 ]; then
    if [ "$PKG" = "zorphy" ]; then
        # The `zorphy` sweep owns both trees: the test command reads the
        # annotation runtime, so a change there must fire the gate.
        LIB_PATHS=(zorphy/lib zorphy_annotation/lib)
    else
        LIB_PATHS=("$PKG/lib")
    fi
fi
for path in "${LIB_PATHS[@]}"; do args+=(--lib-path "$path"); done
for glob in "${EXCLUDES[@]}"; do args+=(--exclude "$glob"); done

# The report pair and its run marker are the evidence this repo commits. Only
# ask for them when a sweep was actually recorded: `--emit-shard-config` and a
# pristine no-op diff never read a report.
emit=0
sweeps=0
for a in "${args[@]}"; do
    case "$a" in
        --emit-shard-config|--emit-shard-plan|--emit-changed-config|--measure-weights|\
            --list-scope|--run) emit=1 ;;
    esac
    case "$a" in
        # The census is a sweep too: it runs mutation_test over the scoped
        # files with a no-op command, so it writes each mutant into the real
        # source and restores it exactly like --run does.
        --run|--measure-weights) sweeps=1 ;;
    esac
done
if [ "$emit" -eq 0 ] && [ -n "$report" ]; then
    # A shard can own only pure barrels, whose sweep records zero mutants. The
    # waiver is evidence-backed: every scoped file needs a `0 / 0` row in the
    # HTML completeness report, which an empty or truncated report cannot fake.
    args+=(--require-cover)
    args+=(--allow-zero-mutants)
    args+=(--zero-mutant-evidence "$(dirname "$report")/mutation-test-report.html")
    args+=(--head-marker "$(dirname "$report")/mutation-run.head")
fi

# The gate measures the tree the caller is standing in; the package that
# supplies it lives beside this script. `mutation_test` resolves the manifest's
# package-relative `lib/...` entries against the working directory, so the last
# step is to stand in the package being graded, not in the repo root.
TARGET="$(pwd)"
# A sweep writes each mutant into the real source file and restores it
# afterwards, so a kill between those two writes leaves a production file
# holding a mutant — and a restarted sweep reads it as the ORIGINAL, then
# reports the real source as a survivor (issue #820). The tree guard owns that
# invariant: it refuses to start on an already-mutated tree and restores the
# swept paths on the way out, interrupted or not. Grading an existing report
# sweeps nothing and must never touch the tree, so only `--run` and the
# `--measure-weights` census go through it.
if [ "$sweeps" -eq 1 ]; then
    GUARD_ROOT="$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null \
        || printf '%s' "$TARGET")"
    cd "$REPO_ROOT/$PKG"
    exec bash "$HERE/mutation_tree_guard.sh" --root "$GUARD_ROOT" \
        --exec "${LIB_PATHS[@]}" -- \
        dart run zuraffa_mutation_gate:zmutation_gate --root "$TARGET" "${args[@]}"
fi
cd "$REPO_ROOT/$PKG"
exec dart run zuraffa_mutation_gate:zmutation_gate --root "$TARGET" "${args[@]}"
