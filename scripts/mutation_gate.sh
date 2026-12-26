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
# A manifest that reaches into a sibling package (this one names
# `../zorphy_annotation/...`) is the one exception: `mutation_test` 2.x refuses
# `..`, so the gate re-spells the emitted config from the repository root. The
# adapter normalizes `--emit-changed-config` to that spelling in every case
# (the engine only re-roots when the slice itself escapes), so a sweep of an
# emitted config always starts at the repository root while its commands run in
# `zorphy/`.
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
#     `zmutation_gate tree-guard`: the swept paths must be clean before it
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
# The list itself lives in `zorphy/mutation-exclusions.txt`, beside the manifest,
# because a shell array is the one queue nothing could measure: no census counted
# it, no ratchet walked it, and a new exemption could be added here without a line
# of evidence. The shared gate owns it now:
#
#   dart run zuraffa_mutation_gate:zmutation_gate exclusions --strict --budget 0
#   dart run zuraffa_mutation_gate:zmutation_gate exclusions --probe <path>
#
# `--probe` sweeps one file alone under a wall clock, records the verdict in
# `mutation-exclusion-probes.txt` and promotes a clean file into the manifest;
# `--strict` fails on any row without a probe behind it. Precedent for a
# promotion: `emission_name_helpers.dart` sat out here until it was measured —
# 2 mutants, 0 survived, 2m37s — and joined `zorphy/mutation-scope.xml`.

# The package this invocation grades. `zorphy`, `zorphy_annotation` and
# `zorphy_migrator` each own a manifest and a test command; the engine, the shard
# maths and the report grading are the shared package's.
PKG="${ZORPHY_GATE_PACKAGE:-zorphy}"

args=()
have_scope=0
have_lib=0
report=""
# The emit-changed-config half is post-processed (see append_promoted_entries),
# so its inputs are kept by name instead of only inside `args`.
base_ref=""
head_ref=""
emit_changed=""
scope_path=""
# The diff-namespace trees a sweep writes into, collected here because the
# tree guard needs the same list on its own command line (issue #820).
LIB_PATHS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --base)
            base_ref="$2"; args+=("$1" "$2"); shift 2 ;;
        --head)
            head_ref="$2"; args+=("$1" "$2"); shift 2 ;;
        --run|--weights|--measure-weights|--emit-shard-plan)
            args+=("$1" "$2"); shift 2 ;;
        --report)
            report="$2"; args+=(--report "$2"); shift 2 ;;
        --scope)
            scope_path="$2"; args+=(--config "$2"); have_scope=1; shift 2 ;;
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
            emit_changed="$2"; args+=(--emit-changed-config "$2"); shift 2 ;;
        --command-timeout)
            # Bound each mutant's test command in the manifest this run emits, so a
            # machine sweeping several shards at once does not turn verdicts into
            # timeouts. Falls back to $MUTATION_COMMAND_TIMEOUT in the package.
            args+=(--command-timeout "$2"); shift 2 ;;
        --changed-since)
            # Merge-gate guard: prove the changed slice (merge base..HEAD) and
            # sweep it. The engine owns this flag and narrows the sweep to that
            # slice once — do NOT also pass --base/--head here (that would
            # double-narrow).
            args+=(--changed-since "$2"); shift 2 ;;
        --allow-local-full)
            # Local consent for a full-scope run; the harness refuses one without
            # it. The engine owns the flag and reads it top-level — passing it
            # via --engine-arg does NOT reach the gate (the engine treats
            # --engine-arg as per-mutant test args), so forward it directly.
            args+=(--allow-local-full); shift ;;
        --engine-arg)
            # One extra mutation_test argument, forwarded verbatim and in order.
            args+=(--engine-arg "$2"); shift 2 ;;
        *)
            echo "mutation_gate: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ "$have_scope" -eq 0 ] && args+=(--config "$PKG/mutation-scope.xml")
# The manifest the engine reads, in the caller's namespace: a promotion is
# computed per manifest, and this is the one this invocation judges.
MANIFEST="${scope_path:-$PKG/mutation-scope.xml}"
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

# Declared exclusions, READ from the registry the shared gate owns
# (`zorphy/mutation-exclusions.txt`) instead of a shell array hard-coded here: a
# change to one of them owes no mutation evidence, because their own suite grades
# them and a sweep cannot run them at all. The array was the drift — a row could
# be added without a line of evidence and nothing measured it. The registry is
# also what `zmutation_gate exclusions --probe` reads and promotes from, so there
# is one list, not two.
if [ "$PKG" = 'zorphy' ] && [ -f "$REPO_ROOT/zorphy/mutation-exclusions.txt" ]; then
    while IFS=$'\t' read -r excluded reason; do
        case "$excluded" in
            ''|'#'*) continue ;;
        esac
        args+=(--exclude "zorphy/$excluded")
    done < "$REPO_ROOT/zorphy/mutation-exclusions.txt"
fi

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
# `--emit-changed-config` answers "which changed SOURCES are scoped", and a
# scope promotion changes the manifest, not a source: the merge that re-admits
# a file emits nothing and the push twin skips the sweep (issue #981). The
# first sweep of a newly scoped file is the one that decides whether its
# assertions exist at all, so the slice is widened with the entries the head
# manifest adds over the base's. It is computed per manifest, and only for the
# trees this gate owns (`--lib-path`, the diff namespace LIB_PATHS already
# speaks): an entry outside them belongs to the other gate's sweep.
#
# Only ADDED entries: a removal creates no unswept mutant, and re-sweeping the
# whole scope on every promotion would re-buy the 6-hour sweep the pushed slice
# exists to avoid. A reordered or re-commented manifest adds nothing and stays
# a no-op, the same rule `scripts/mutation_scope_delta.sh` applies.
#
# A promoted file with zero mutants is not special-cased here: the slice is
# emitted, the sweep runs, and the gate's existing `--allow-zero-mutants` +
# zero-mutant-evidence path answers it (a quietly emptied slice would not).
append_promoted_entries() {
    local out manifest="$TARGET/$MANIFEST"
    case "$emit_changed" in
        /*) out="$emit_changed" ;;
        *) out="$TARGET/$emit_changed" ;;
    esac
    [ -f "$manifest" ] || return 0

    local entry normalized stored path keep dup f files=()

    # A cross-package manifest is emitted in TWO namespaces: the engine's
    # ScopeNamespace re-spells from the repository root only when an entry in
    # the document it translates escapes the manifest's directory, so a diff
    # touching a sibling comes back root-relative while an in-package-only diff
    # stays package-relative. The documented contract is root-relative
    # (zuraffa_mutation_gate README, #78) and the sweep that consumes this file
    # has ONE root, so both shapes are normalized to it here.
    local cross=0 translated=0
    if grep -q '<file>\.\./' "$manifest"; then
        cross=1
        if [ -f "$out" ]; then
            local declared emitted
            declared="$(sed -n 's:.*<command[^>]*working-directory="\([^"]*\)".*:\1:p' "$manifest" | head -1)"
            emitted="$(sed -n 's:.*<command[^>]*working-directory="\([^"]*\)".*:\1:p' "$out" | head -1)"
            if [ -n "$emitted" ] && [ "$emitted" != "$declared" ]; then
                translated=1
            fi
        fi
    fi
    # One entry in the repository-root spelling. The engine's own slice is
    # already there when it translated; anything else is anchored at $PKG.
    # A manifest that never leaves its package keeps its spelling unchanged.
    root_entry() {
        if [ "$cross" -eq 0 ] || [ "$translated" -eq 1 ]; then
            printf '%s' "$1"
            return
        fi
        case "$1" in
            ../*) printf '%s' "${1#../}" ;;
            *) printf '%s/%s' "$PKG" "$1" ;;
        esac
    }
    # A promotion is read from the manifest, so it is ALWAYS package-relative,
    # never in the engine's translated spelling.
    promotion_entry() {
        case "$1" in
            ../*) printf '%s' "${1#../}" ;;
            *) printf '%s/%s' "$PKG" "$1" ;;
        esac
    }

    # The engine's own slice first, narrowed to the trees this gate owns. Since
    # zuraffa_mutation_gate 0.11.x the engine widens `--emit-changed-config`
    # with every entry the head manifest adds over the base's (the #981 fix),
    # and it does not consult `--lib-path` while doing it: a manifest naming
    # another repo's file would hand this sweep a path outside its write
    # namespace - and `tree-guard` guards LIB_PATHS only, so
    # nothing downstream would refuse the mutant write.
    if [ -f "$out" ]; then
        while IFS= read -r entry; do
            [ -n "$entry" ] || continue
            entry="${entry#<file>}"
            entry="${entry%</file>}"
            if [ "$cross" -eq 0 ]; then
                # The manifest never leaves its package: the historical shape
                # is unchanged -- filter in the diff namespace, store the
                # manifest's own spelling.
                case "$entry" in
                    ../*) normalized="${entry#../}" ;;
                    *) normalized="$PKG/$entry" ;;
                esac
                stored="$entry"
            else
                # One spelling for both: repository-root-relative.
                normalized="$(root_entry "$entry")"
                stored="$normalized"
            fi
            keep=0
            for path in "${LIB_PATHS[@]}"; do
                case "$normalized" in
                    "$path"/*) keep=1; break ;;
                esac
            done
            [ "$keep" -eq 1 ] || continue
            dup=0
            for f in ${files[@]+"${files[@]}"}; do
                if [ "$f" = "$stored" ]; then dup=1; break; fi
            done
            if [ "$dup" -eq 0 ]; then files+=("$stored"); fi
        done < <(grep -o '<file>[^<]*</file>' "$out" || true)
    fi

    # Then the promotions the head manifest adds over the base's, under the same
    # tree filter: an entry outside them belongs to the other gate's sweep.
    # Only ADDED entries: a removal creates no unswept mutant, and re-sweeping
    # the whole scope on every promotion would re-buy the 6-hour sweep the
    # pushed slice exists to avoid. A reordered or re-commented manifest adds
    # nothing and stays a no-op, the same rule `mutation_scope_delta.sh` applies.
    #
    # A promoted file with zero mutants is not special-cased here: the slice is
    # emitted, the sweep runs, and the gate's existing `--allow-zero-mutants` +
    # zero-mutant-evidence path answers it (a quietly emptied slice would not).
    local before after added
    before="$(git -C "$TARGET" show "$base_ref:$MANIFEST" 2>/dev/null \
        | grep -o '<file>[^<]*</file>' || true)"
    after="$(grep -o '<file>[^<]*</file>' "$manifest" || true)"
    added="$(comm -13 <(printf '%s\n' "$before" | LC_ALL=C sort -u) \
        <(printf '%s\n' "$after" | LC_ALL=C sort -u) || true)"

    local kept=()
    while IFS= read -r entry; do
        [ -n "$entry" ] || continue
        entry="${entry#<file>}"
        entry="${entry%</file>}"
        normalized="$(promotion_entry "$entry")"
        for path in "${LIB_PATHS[@]}"; do
            case "$normalized" in
                "$path"/*)
                    if [ "$cross" -eq 1 ]; then kept+=("$normalized")
                    else kept+=("$entry"); fi
                    break ;;
            esac
        done
    done <<< "$added"

    # Union, deduplicated: a source change and a promotion in one push must
    # sweep each file once. Indexed-array dedupe, not an associative array:
    # this script also runs under macOS's bash 3.2.
    for entry in ${kept[@]+"${kept[@]}"}; do
        dup=0
        for f in ${files[@]+"${files[@]}"}; do
            if [ "$f" = "$entry" ]; then dup=1; break; fi
        done
        if [ "$dup" -eq 0 ]; then files+=("$entry"); fi
    done

    # Nothing this gate owns was touched or promoted: emit NO slice, not an
    # empty manifest (a zero-file config would be swept as a zero-mutant pass).
    if [ ${#files[@]} -eq 0 ]; then
        rm -f "$out"
        return 0
    fi

    # The command travels with the subset: a slice is swept by the scope's own
    # test command, never a re-derived one. The engine's slice already carries
    # it; a promotion-only slice borrows it from the manifest.
    local commands="" commands_from_manifest=0
    if [ -f "$out" ]; then
        commands="$(sed -n '/<commands>/,/<\/commands>/p' "$out")"
    fi
    if [ -z "$commands" ]; then
        commands="$(sed -n '/<commands>/,/<\/commands>/p' "$manifest")"
        commands_from_manifest=1
    fi
    # A root-relative sweep runs the package's commands from $PKG: the engine
    # already moved them when it translated the document, and a document (or a
    # borrow from the manifest) still written for the package directory is
    # re-anchored here.
    if [ "$cross" -eq 1 ] && [ -n "$commands" ] \
        && { [ "$translated" -eq 0 ] || [ "$commands_from_manifest" -eq 1 ]; }; then
        local rewritten="" line dir
        while IFS= read -r line; do
            case "$line" in
                *'<commands'*) ;;
                *'<command '*|*'<command>'*)
                    case "$line" in
                        *'working-directory="'*)
                            dir="${line#*working-directory=\"}"
                            dir="${dir%%\"*}"
                            case "$dir" in
                                "$PKG"|"$PKG"/*) ;;
                                .) line="${line/working-directory=\".\"/working-directory=\"$PKG\"}" ;;
                                *) line="${line/working-directory=\"$dir\"/working-directory=\"$PKG/$dir\"}" ;;
                            esac ;;
                        *)
                            line="${line/<command/<command working-directory=\"$PKG\"}" ;;
                    esac ;;
            esac
            rewritten+="$line"$'\n'
        done <<< "$commands"
        commands="${rewritten%$'\n'}"
    fi

    {
        echo '<mutations version="1.2">'
        echo '<files>'
        printf '<file>%s</file>\n' "${files[@]}"
        echo '</files>'
        if [ -n "$commands" ]; then
            printf '%s\n' "$commands"
        fi
        echo '</mutations>'
    } > "$out.tmp"
    mv "$out.tmp" "$out"
    if [ ${#kept[@]} -gt 0 ]; then
        echo "mutation_gate: the range promotes ${#kept[@]} file(s) into $MANIFEST; widening the slice" >&2
    fi
}

if [ "$sweeps" -eq 1 ]; then
    # The shared guard reports a root it cannot discover as a successful no-op:
    # exit 0, wrapped command never run. `set -e` cannot see that, so discovery
    # is validated here, where the failure is still visible: a sweep that
    # cannot be undone must never read as a clean one.
    GUARD_ROOT="$(git -C "$TARGET" rev-parse --show-toplevel 2>/dev/null)" || {
        echo "mutation_gate: $TARGET is not a git work tree — a sweep there cannot be undone" >&2
        exit 2
    }
    cd "$REPO_ROOT/$PKG"
    # The gate owns the guard (`tree-guard --path … --exec --`), so the swept
    # slice is checked and restored by the same code that guards every other
    # sweep, and this adapter keeps only the paths and the command.
    guard=(--root "$GUARD_ROOT" tree-guard)
    for path in "${LIB_PATHS[@]}"; do
        guard+=(--path "$path")
    done
    exec dart run zuraffa_mutation_gate:zmutation_gate "${guard[@]}" --exec -- \
        dart run zuraffa_mutation_gate:zmutation_gate --root "$TARGET" "${args[@]}"
fi
cd "$REPO_ROOT/$PKG"
if [ -n "$emit_changed" ] && [ -n "$base_ref" ] && [ -n "$head_ref" ]; then
    # Not `exec`: the emitted slice is widened with any scope promotion before
    # the caller reads it (append_promoted_entries).
    dart run zuraffa_mutation_gate:zmutation_gate --root "$TARGET" "${args[@]}"
    append_promoted_entries
    exit 0
fi
exec dart run zuraffa_mutation_gate:zmutation_gate --root "$TARGET" "${args[@]}"
