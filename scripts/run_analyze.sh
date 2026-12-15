#!/bin/bash
export PATH=/opt/flutter/bin:$PATH
cd /workspace/zorphy/zorphy
# Unique temp files instead of predictable /tmp names that a concurrent run (or
# a planted symlink) could clobber; the paths are printed so they stay findable
# (issue #1111).
error_counts="$(mktemp "${TMPDIR:-/tmp}/zorphy-error-counts.XXXXXX")" \
  || { echo "run_analyze: could not allocate a report file in ${TMPDIR:-/tmp}" >&2; exit 1; }
error_total="$(mktemp "${TMPDIR:-/tmp}/zorphy-error-total.XXXXXX")" \
  || { rm -f -- "$error_counts"; echo "run_analyze: could not allocate a report file in ${TMPDIR:-/tmp}" >&2; exit 1; }
# Both reports are kept after a successful run (their paths are printed below),
# and removed on any other exit so a failed run does not leak them.
trap 'rm -f -- "$error_counts" "$error_total"' EXIT
dart analyze --format machine 2>&1 | grep "^ERROR" | cut -d'|' -f3 | sort | uniq -c | sort -rn > "$error_counts"
dart analyze --format machine 2>&1 | grep -c "^ERROR" > "$error_total"
trap - EXIT
echo "done: $error_counts $error_total"
