#!/bin/bash
export PATH=/opt/flutter/bin:$PATH
cd /workspace/zorphy/zorphy
# Unique temp files instead of predictable /tmp names that a concurrent run (or
# a planted symlink) could clobber; the paths are printed so they stay findable
# (issue #1111).
error_counts="$(mktemp "${TMPDIR:-/tmp}/zorphy-error-counts.XXXXXX")"
error_total="$(mktemp "${TMPDIR:-/tmp}/zorphy-error-total.XXXXXX")"
dart analyze --format machine 2>&1 | grep "^ERROR" | cut -d'|' -f3 | sort | uniq -c | sort -rn > "$error_counts"
dart analyze --format machine 2>&1 | grep -c "^ERROR" > "$error_total"
echo "done: $error_counts $error_total"
