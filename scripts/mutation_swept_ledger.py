#!/usr/bin/env python3
"""mutation_swept_ledger.py — the record of which scoped files have been graded.

A scope promotion changes the manifest, not a source. The push twin grades the
*changed sources* of one push, so the merge that re-admits a file grades nothing
— and if a later merge cancels that push run, the file is never graded at all
while the manifest claims it is. That is not hypothetical: #982 promoted
`project_validator.dart` into `zorphy/mutation-scope.xml`, #983 landed seconds
later and cancelled its run, and master has since swept "no scoped file" twice
for ranges that contained no source change.

`zorphy/mutation-swept.txt` is the missing state: one `zorphy/`-rooted path per
line, added only after that file's mutants were graded with zero survivors.
`scripts/mutation_ratchet.sh` sweeps every scoped file the ledger does not name,
before it touches the backlog — a scoped-but-never-graded file is a bigger hole
than an ungraded backlog entry, and the ratchet is the pass that runs unattended.

The ledger is a record, not a gate: `check` fails on a row that names no scope
entry, on a duplicate and on a malformed line, but NOT on a scoped file missing
from the ledger. That last case is the ratchet's work, and making it a red gate
would turn one merge into a repository that cannot go green until a four-hour
schedule runs.

Usage:
  python3 scripts/mutation_swept_ledger.py missing \\
      --manifest zorphy/mutation-scope.xml --ledger zorphy/mutation-swept.txt
      One repo-relative path per scoped file the ledger does not name.

  python3 scripts/mutation_swept_ledger.py batch \\
      --manifest ... --ledger ... --weights zorphy/mutation-weights.txt \\
      --budget 60 --max-files 3
      The unswept files this pass sweeps, as `<mass>\\t<path>` ascending.

  python3 scripts/mutation_swept_ledger.py record \\
      --ledger zorphy/mutation-swept.txt --row zorphy/lib/src/x.dart [--row ...]
      Append rows, keeping the file sorted and deduplicated.

  python3 scripts/mutation_swept_ledger.py check \\
      --manifest ... --ledger ...
      Exit 1 on a ghost row, a duplicate or a malformed line.
"""

import os
import sys

HEADER = """\
# Files graded by a mutation sweep with zero survivors, one repo-relative path
# per line. `scripts/mutation_ratchet.sh` sweeps every scoped file this list
# does not name; see `scripts/mutation_swept_ledger.py` for why the list exists.
#
# The baseline is the scope as it stood when this file was introduced: a file
# promoted before that moment was graded by the PR shards or a ratchet pass, and
# re-deriving each one is not possible from the tree. Three files are withheld
# because no sweep has graded them clean: `lib/src/cli/services/project_validator.dart`
# (its push run was cancelled by the next merge, issue #981),
# `lib/src/freezed_detector.dart` (graded by its own unit file only, which left
# survivors) and `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` (2 of
# 16 mutants survived because the ladder ran no annotation test, #989). The
# ratchet sweeps them before it touches the backlog. A row is WITHDRAWN, never
# kept, when a later sweep finds a survivor: the ledger records evidence, not
# ambition.
"""


def normalize(manifest, entry):
    """A manifest entry as the path the ledger spells it.

    A manifest under `zorphy/` reaches its siblings with `../` entries (the
    annotation and migrator trees), and the migrator's own manifest lists plain
    `lib/...` paths. Both spellings resolve to a repository-relative path, keyed
    by the package DIRECTORY NAME: the manifest may be named relatively by the
    ratchet and absolutely by a test, and only the last segment is the package.
    """
    entry = entry.strip()
    if entry.startswith('../'):
        return entry[3:]
    package = os.path.basename(os.path.dirname(manifest))
    return package + '/' + entry if package else entry


def manifest_entries(manifest):
    """Every `<file>` entry in a manifest, normalized, in file order."""
    if not os.path.exists(manifest):
        return []
    rows = []
    with open(manifest, errors='replace') as handle:
        for line in handle:
            line = line.strip()
            if not line.startswith('<file>') or not line.endswith('</file>'):
                continue
            rows.append(normalize(manifest, line[len('<file>'):-len('</file>')]))
    return rows


def require_manifests(manifests):
    """A requested manifest that does not exist is a configuration error.

    Reading it as an empty manifest would silently report no unswept work and
    send the ratchet back to backlog promotion, so a mistyped or moved scope
    path must fail loudly instead (review on #986).
    """
    missing = [path for path in manifests if not os.path.exists(path)]
    for path in missing:
        sys.stderr.write('mutation_swept_ledger: no manifest at %s\n' % path)
    return bool(missing)


def ledger_rows(path):
    """The ledger's rows: comments and blank lines dropped."""
    if not os.path.exists(path):
        return []
    rows = []
    with open(path, errors='replace') as handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith('#'):
                continue
            rows.append(line)
    return rows


def cmd_missing(manifests, ledger):
    if require_manifests(manifests):
        return 2
    known = set(ledger_rows(ledger))
    seen = set()
    for manifest in manifests:
        for row in manifest_entries(manifest):
            if row in known or row in seen:
                continue
            seen.add(row)
            print(row)
    return 0


def mass_table(paths):
    """`<path> <count>` rows, keyed the way the ledger spells a path.

    A weights table is package-relative (`lib/src/x.dart`, and `../<pkg>/lib/…`
    for a sibling it reaches), while the ledger is repository-relative. Keying
    them as written would read every mass as 0 — the same spelling trap that put
    a 250-mutant batch behind a 90-minute timeout (zorphy#836).
    """
    mass = {}
    for path in paths:
        if not path or not os.path.exists(path):
            continue
        package = os.path.basename(os.path.dirname(path))
        with open(path, errors='replace') as handle:
            for line in handle:
                line = line.strip()
                if not line or line.startswith('#'):
                    continue
                parts = line.split()
                if len(parts) != 2:
                    continue
                entry = parts[0]
                if entry.startswith('../'):
                    entry = entry[3:]
                elif entry.startswith('./'):
                    entry = entry[2:]
                # Only a bare package-relative row (`lib/…`) needs the prefix. A
                # table also carries `../<pkg>/lib/…` rows for the siblings this
                # manifest reaches, and those already carry their package — the
                # double prefix is what read every sibling's mass as 0 (#836).
                if package and entry.startswith('lib/'):
                    entry = package + '/' + entry
                try:
                    mass[entry] = int(parts[1])
                except ValueError:
                    continue
    return mass


def select(unswept, mass, budget, max_files):
    """The batch: cheapest first, unmeasured as 0, the first file always taken.

    An unmeasured file reads as 0 rather than being skipped — the backlog
    selection skips what it cannot count, but an unswept scoped file must not
    be dropped for want of a number: nobody ever graded it, which is the whole
    reason it is here. The first file is taken even when it alone exceeds the
    budget, the same rule `mutation_ratchet_batch.py` applies, because an empty
    batch is not a smaller batch, it is a hole left standing.
    """
    order = sorted((mass.get(path, 0), path) for path in unswept)
    batch = []
    total = 0
    for count, path in order:
        if len(batch) >= max_files:
            break
        if batch and total + count > budget:
            continue
        batch.append((count, path))
        total += count
    return batch


def cmd_batch(manifests, ledger, weights, budget, max_files):
    if require_manifests(manifests):
        return 2
    unswept = []
    known = set(ledger_rows(ledger))
    for manifest in manifests:
        for row in manifest_entries(manifest):
            if row not in known and row not in unswept:
                unswept.append(row)
    for count, path in select(unswept, mass_table(weights), budget, max_files):
        print('%d\t%s' % (count, path))
    return 0


def cmd_record(ledger, new_rows):
    rows = set(ledger_rows(ledger))
    rows.update(new_rows)
    # Rewriting from the constant HEADER would silently drop any comment a
    # human added to the ledger, so every existing comment line is kept, in
    # file order (review on #986).
    comments = []
    if os.path.exists(ledger):
        with open(ledger, errors='replace') as handle:
            comments = [line.rstrip('\n') for line in handle
                        if line.lstrip().startswith('#')]
    os.makedirs(os.path.dirname(ledger) or '.', exist_ok=True)
    with open(ledger, 'w') as handle:
        if comments:
            handle.write(''.join(line + '\n' for line in comments))
        else:
            handle.write(HEADER)
        for row in sorted(rows):
            handle.write(row + '\n')
    return 0


def cmd_check(manifests, ledger):
    scoped = set()
    for manifest in manifests:
        scoped.update(manifest_entries(manifest))
    rows = ledger_rows(ledger)
    problems = []

    seen = set()
    for row in rows:
        if row in seen:
            problems.append('duplicate row: %s' % row)
            continue
        seen.add(row)
        if row.startswith('/') or ' ' in row or not row.endswith('.dart'):
            problems.append('malformed row: %s' % row)
            continue
        if row not in scoped:
            problems.append(
                'ghost row: %s is in the ledger but in no manifest' % row)

    for problem in problems:
        sys.stderr.write('mutation_swept_ledger: %s\n' % problem)
    return 1 if problems else 0


def main(argv):
    if not argv:
        sys.stderr.write(__doc__)
        return 2
    command = argv[0]
    manifests = []
    ledger = None
    extra = []
    weights = []
    budget = 60
    max_files = 3
    rest = argv[1:]
    index = 0
    while index < len(rest):
        argument = rest[index]
        if argument in ('--manifest', '--ledger', '--row', '--weights'):
            if index + 1 >= len(rest):
                sys.stderr.write(
                    'mutation_swept_ledger: %s needs a value\n' % argument)
                return 2
            value = rest[index + 1]
            if argument == '--manifest':
                manifests.append(value)
            elif argument == '--ledger':
                ledger = value
            elif argument == '--weights':
                weights.append(value)
            else:
                extra.append(value)
            index += 2
            continue
        if argument in ('--budget', '--max-files'):
            if index + 1 >= len(rest):
                sys.stderr.write(
                    'mutation_swept_ledger: %s needs a value\n' % argument)
                return 2
            try:
                value = int(rest[index + 1])
            except ValueError:
                sys.stderr.write(
                    'mutation_swept_ledger: %s needs a number, not %s\n'
                    % (argument, rest[index + 1]))
                return 2
            if argument == '--budget':
                budget = value
            else:
                max_files = value
            index += 2
            continue
        sys.stderr.write(
            'mutation_swept_ledger: unknown argument: %s\n' % argument)
        return 2

    if ledger is None:
        sys.stderr.write('mutation_swept_ledger: --ledger is required\n')
        return 2

    if command == 'missing':
        return cmd_missing(manifests, ledger)
    if command == 'batch':
        return cmd_batch(manifests, ledger, weights, budget, max_files)
    if command == 'record':
        if not extra:
            sys.stderr.write('mutation_swept_ledger: record needs --row\n')
            return 2
        return cmd_record(ledger, extra)
    if command == 'check':
        return cmd_check(manifests, ledger)

    sys.stderr.write('mutation_swept_ledger: unknown command: %s\n' % command)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
