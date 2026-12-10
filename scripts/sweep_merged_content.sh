#!/usr/bin/env bash
# sweep_merged_content.sh — post-merge orphan sweep (issue #315).
#
# The backstop to the pre-push gate: for every PR closed-as-merged in the last
# 90 days, assert its merge commit is an ancestor of the base branch (master).
# Any PR whose merge commit is NOT on master is an ORPHANED MERGE — GitHub shows
# "MERGED" but the content never reached the default branch (the 3.0.0-dev.4 /
# #304 failure). The sweep files (or reopens) an issue per orphan so it is
# re-landed immediately.
#
# Runs in CI on a weekly cron and on release, and can be run by hand:
#   GH_PR_LIST_JSON='<json lines>' scripts/sweep_merged_content.sh   # offline
#   scripts/sweep_merged_content.sh                                  # via gh
#
# The merged-PR inventory comes from `gh pr list` by default; tests inject
# GH_PR_LIST_JSON (JSON Lines: {number, mergeCommit:{oid}, baseRefName}).
#
# A merge whose mergedAt is before the recorded rewrite epoch
# (`.github/stacked-pr-sweep-epoch`) is retired lineage: the base's history was
# re-authored there, so its SHA cannot be an ancestor even though its content is
# on the base. Those are counted and reported once, never filed. Everything at or
# after the epoch is checked strictly.
#
# Exit: 0 = every merged PR's content is on the base branch (or predates the
# rewrite epoch), 1 = orphan(s) found (an issue is filed/reopened for each).

set -euo pipefail

BASE="${SWEEP_BASE:-master}"
BASE_REF="$BASE"
DAYS="${SWEEP_DAYS:-90}"

# The history-rewrite epoch (issue #315, #618). An identity rewrite re-authors
# every commit, so a PR merged before it keeps its CONTENT but not its SHA: the
# merge commit GitHub recorded belongs to the retired lineage and can never be an
# ancestor of the rebuilt base. Checking those by ancestry reports content loss
# that did not happen, and files one issue per pre-rewrite PR — the 2026-12-04
# canonicalization rewrite alone produced 176 of them.
#
# So the epoch is recorded ONCE, in the tree, with its reason. A merge whose
# mergedAt is before the epoch is retired lineage: counted, reported, never an
# orphan. Every merge at or after the epoch is still checked strictly, which is
# what keeps this backstop's teeth. The file is deliberately data, not an env
# var: a one-off `SWEEP_DAYS`/`SWEEP_EPOCH` on the command line would silence a
# genuine orphan for that run and leave no reviewable trace.
EPOCH_FILE="${SWEEP_EPOCH_FILE:-.github/stacked-pr-sweep-epoch}"
if [ ! -f "$EPOCH_FILE" ]; then
  EPOCH_FILE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/$EPOCH_FILE"
fi
SWEEP_EPOCH=""
EPOCH_DISPLAY=".github/stacked-pr-sweep-epoch"
if [ -f "$EPOCH_FILE" ]; then
  SWEEP_EPOCH="$(awk '$1 == "epoch" { print $2; exit }' "$EPOCH_FILE")"
  # Fail closed on a malformed epoch: a typo must never quietly turn the guard
  # off (an unreadable epoch would otherwise read as "no epoch — check all",
  # which is fine, or as garbage, which is not).
  if ! python3 -c 'import datetime,sys; datetime.datetime.fromisoformat(sys.argv[1].replace("Z","+00:00"))' "$SWEEP_EPOCH" 2>/dev/null; then
    echo "sweep_merged_content: $EPOCH_DISPLAY has no parseable 'epoch <ISO-8601>' line — failing closed" >&2
    exit 1
  fi
fi

# Resolve the base ref: a tag / release checkout may have no local `master`,
# only `origin/master`. Prefer a local base, fall back to the remote-tracking
# ref so the ancestry sweep still has a base to compare against (issue #322).
# Keep BASE as the display name so orphan issue identities stay checkout-independent.
if ! git rev-parse --verify --quiet "$BASE_REF" >/dev/null; then
  if git rev-parse --verify --quiet "origin/$BASE_REF" >/dev/null; then
    BASE_REF="origin/$BASE_REF"
  fi
fi

# A local base that the remote-tracking one CONTAINS is a stale checkout, and
# judging ancestry against it reports every merge since it fell behind as
# orphaned content. Measured on zorphy: the main clone's `master` sat 169 commits
# behind `origin/master`, so a release cut from it reported 26 orphaned merges —
# including one whose merge commit *was* the tip of origin/master. Prefer the
# newer of the two; `BASE` stays the display name either way, so orphan issue
# identities do not change with the checkout.
if [ "$BASE_REF" = "$BASE" ] \
    && git rev-parse --verify --quiet "origin/$BASE" >/dev/null \
    && git merge-base --is-ancestor "$BASE_REF" "origin/$BASE" 2>/dev/null \
    && [ "$(git rev-parse "$BASE_REF")" != "$(git rev-parse "origin/$BASE")" ]; then
  echo "sweep_merged_content: local $BASE is behind origin/$BASE — judging against the remote-tracking base" >&2
  BASE_REF="origin/$BASE"
fi

# The merged-PR inventory. An explicitly provided GH_PR_LIST_JSON is the offline
# path and is used verbatim (an empty value is a legitimate "no merged PRs").
# Otherwise the inventory comes from `gh`, and a lookup failure FAILS CLOSED
# (non-zero): a network/auth error must never be read as an empty inventory that
# lets orphaned content pass the backstop (issue #322).
if [ "${GH_PR_LIST_JSON+x}" = x ]; then
  pr_json="$GH_PR_LIST_JSON"
else
  if ! pr_json="$(gh pr list --state merged --limit 300 \
      --json number,title,mergeCommit,baseRefName,mergedAt --jq '.[]')"; then
    echo "sweep_merged_content: gh pr list failed (network/auth) — failing closed" >&2
    exit 1
  fi
fi

if [ -z "$pr_json" ]; then
  # An EMPTY inventory from `gh` is not evidence of nothing to check: it is what
  # a query that looked at the wrong repository returns, and passing on it makes
  # this backstop silent in exactly the situation it exists to catch. Only an
  # explicitly supplied `GH_PR_LIST_JSON=""` is a legitimate "no merged PRs".
  if [ "${GH_PR_LIST_JSON+x}" = x ]; then
    echo "sweep_merged_content: no merged PRs in the supplied inventory — OK"
    exit 0
  fi
  echo "sweep_merged_content: gh returned an empty merged-PR inventory — failing closed (set GH_PR_LIST_JSON for an offline run)" >&2
  exit 1
fi

# The SWEEP_DAYS window: a merged PR older than this many days is outside the
# sweep. Computed with python3 (portable across GNU/BSD `date`). Records with a
# missing/unparseable mergedAt are kept (fail-safe toward checking, never a
# silent skip).
cutoff="$(python3 -c 'import datetime,sys; print((datetime.date.today()-datetime.timedelta(days=int(sys.argv[1]))).isoformat())' "$DAYS")"

# Scope the sweep to PRs whose base is the default branch (issue #328). A PR
# merged into a stack/release branch is validated transitively by that branch's
# own merge-to-master, not by its own merge commit being on master — checking it
# here false-positives. A record with no baseRefName is kept (fail-safe toward
# checking, never a silent skip).
pr_pairs="$(printf '%s\n' "$pr_json" | python3 -c '
import sys, json, datetime
cutoff = datetime.date.fromisoformat(sys.argv[1])
base = sys.argv[2]
def parse_ts(value):
    value = (value or "").strip()
    if not value:
        return None
    try:
        return datetime.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
epoch = parse_ts(sys.argv[3])
for line in sys.stdin:
    line = line.strip()
    if not line:
        continue
    try:
        d = json.loads(line)
    except json.JSONDecodeError:
        continue
    base_ref = d.get("baseRefName") or ""
    if base_ref and base_ref != base:
        continue
    merged = (d.get("mergedAt") or "")[:10]
    if merged:
        try:
            if datetime.date.fromisoformat(merged) < cutoff:
                continue
        except ValueError:
            pass
    oid = (d.get("mergeCommit") or {}).get("oid") or ""
    if not oid:
        continue
    # A merge before the recorded rewrite epoch predates the current lineage.
    # A record with no parseable mergedAt stays in scope (fail-safe toward
    # checking, never a silent skip).
    merged_ts = parse_ts(d.get("mergedAt"))
    scope = "retired" if (epoch and merged_ts and merged_ts < epoch) else "checked"
    print("%s\t%s\t%s\t%s" % (d.get("number", "?"), oid, d.get("title", ""), scope))
' "$cutoff" "$BASE" "$SWEEP_EPOCH")"

if [ -z "$pr_pairs" ]; then
  echo "sweep_merged_content: no merged PRs carry a merge commit — OK"
  exit 0
fi

is_ancestor() {
  git merge-base --is-ancestor "$1" "$BASE_REF" 2>/dev/null
}

# file_orphan_issue <number> <title> — file a new issue, or reopen the existing
# open/closed one, so an orphan is never silently dropped. Idempotent: a PR that
# already has an "orphaned merge: #N" issue is left alone.
file_orphan_issue() {
  local number="$1" title="$2"
  local issue_title="orphaned merge: #$number content not on $BASE"
  if [ "${GH_PR_LIST_JSON+x}" != x ] && command -v gh >/dev/null 2>&1; then
    if gh issue list --search "$issue_title" --state all --limit 1 \
        --json number --jq '.[0].number' 2>/dev/null | grep -q .; then
      echo "  issue already exists for #$number — leaving it"
      return
    fi
    gh issue create \
      --title "$issue_title" \
      --body "PR #$number ($title) is shown as MERGED but its merge commit is not an ancestor of \`$BASE\`. Its content was orphaned by a force-push of the stack base branch (issue #315). Re-land it immediately." \
      >/dev/null 2>&1 || echo "  ⚠️ could not file issue for #$number"
  fi
}

orphans=()
retired=0
while IFS=$'\t' read -r number oid title scope; do
  [ -z "${oid:-}" ] && continue
  if [ "${scope:-checked}" = "retired" ]; then
    retired=$((retired + 1))
    continue
  fi
  if ! is_ancestor "$oid"; then
    orphans+=("#$number")
    echo "orphaned merge: #$number ($title) — $oid not on $BASE" >&2
    file_orphan_issue "$number" "$title"
  fi
done <<< "$pr_pairs"

# One line for the whole retired lineage: pre-rewrite merges are neither checked
# nor filed, and the count makes the skipped surface visible instead of silent.
if [ "$retired" -gt 0 ]; then
  echo "sweep_merged_content: $retired merged PR(s) predate the $SWEEP_EPOCH history rewrite — retired lineage, not checked ($EPOCH_DISPLAY)"
fi

if [ "${#orphans[@]}" -eq 0 ]; then
  echo "sweep_merged_content: OK — every merged PR's content is on $BASE"
  exit 0
fi

unique_orphans="$(printf '%s\n' "${orphans[@]}" | awk '!seen[$0]++')"
echo "❌ sweep_merged_content: ${unique_orphans//$'\n'/ } orphaned merge(s) — re-land immediately" >&2
exit 1