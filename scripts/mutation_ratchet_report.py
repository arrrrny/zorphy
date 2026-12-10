#!/usr/bin/env python3
"""mutation_ratchet_report.py — the ratchet's sweep-report reader.

`scripts/mutation_ratchet.sh` sweeps one promoted batch and then has to turn
mutation_test's XML into the ratchet's report: one row per surviving mutant,
and a MISSING REPORT row when the sweep wrote no XML at all.

The MISSING REPORT row is the only diagnostic a crashed sweep leaves behind,
so it must never crash itself. A crashed Dart process can leave arbitrary
bytes in its output, and decoding that log with the locale codec raised
UnicodeDecodeError before the row was written (zorphy#973) — the diagnostic
was lost exactly when it was needed. The log is read with errors='replace',
last 40 lines only, and the pasted log and manifest are indented so a line
that happens to start with `File:` / `Line:` / `Mutation:` cannot masquerade
as a finding when the report is re-grepped for survivors.

Usage:
  python3 scripts/mutation_ratchet_report.py <mutation-out dir> <report>
      <sweep exit status> <sweep log> <batch manifest>
"""

import collections
import glob
import html
import os
import re
import sys

LOG_TAIL_LINES = 40


def log_tail(logpath, limit=LOG_TAIL_LINES):
    """The sweep log's last `limit` lines, decode-safe.

    A crashed sweep can emit bytes that are not valid UTF-8; the report must
    survive them, so the log is decoded with errors='replace' and streamed
    through a bounded deque instead of read whole into memory just to keep
    forty lines.
    """
    if not os.path.exists(logpath):
        return '(no sweep log)'
    with open(logpath, errors='replace') as handle:
        return ''.join(collections.deque(handle, maxlen=limit)).rstrip('\n')


def manifest_text(manifest):
    if not os.path.exists(manifest):
        return '(no manifest)'
    with open(manifest, errors='replace') as handle:
        return handle.read().rstrip('\n')


def block(text):
    """Indent pasted content so its lines cannot read as report fields."""
    return '\n'.join('  ' + line for line in text.splitlines())


def survivor_rows(candidates):
    rows = []
    for path in candidates:
        with open(path) as handle:
            source = handle.read()
        for m in re.finditer(r'<testcase\b([^>]*?)>(.*?)</testcase>', source, re.S):
            if '<failure' not in m.group(2):
                continue
            detail = re.search(r'<failure[^>]*>(.*?)</failure>', m.group(2), re.S)
            rows.append(html.unescape(detail.group(1)).strip() if detail else '')
    return rows


def missing_report_row(outdir, status, logpath, manifest):
    return (
        'MISSING REPORT\n'
        'File: %s\n'
        'Line: 0\n'
        'Mutation: the sweep wrote no report, so no mutant was graded\n'
        'Sweep exit: %s\n'
        'Batch manifest:\n%s\n'
        'Sweep output (last %d lines):\n%s\n'
        % (outdir, status, block(manifest_text(manifest)), LOG_TAIL_LINES,
           block(log_tail(logpath))))


def main(argv):
    if len(argv) != 5:
        sys.stderr.write(
            'usage: mutation_ratchet_report.py <mutation-out dir> <report> '
            '<status> <sweep log> <manifest>\n')
        return 2
    outdir, report, status, logpath, manifest = argv
    # Every report in the output tree, not the first one: mutation_test may
    # write one file per group, and reading `candidates[0]` hid the survivors
    # of every other file in the batch.
    candidates = sorted(
        glob.glob(os.path.join(outdir, '**', '*.xml'), recursive=True))
    rows = survivor_rows(candidates)
    if not candidates:
        # No report means nothing was graded. Treating it as zero survivors
        # made a sweep that aborted on unmutated source look like a batch of
        # perfect tests. The sweep's own words are the only way to tell an
        # aborted run from a clean one, and they used to go to /dev/null: the
        # report said "no report" and nothing else, so the next person had to
        # reproduce it by hand to learn why.
        rows.append(missing_report_row(outdir, status, logpath, manifest))
    if rows:
        with open(report, 'a') as handle:
            for row in rows:
                handle.write(row + '\n\n')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
