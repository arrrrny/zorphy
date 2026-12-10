#!/usr/bin/env python3
"""mutation_ratchet_batch.py — the ratchet's batch decision, in one testable place.

`scripts/mutation_ratchet.sh` censuses each package's backlog files, then has to
answer exactly one question: which files go into this batch?

Two things make that harder than it looks, and both have already gone wrong once
(zorphy#836):

1. SPELLING. The census runs from `zorphy`, so a sibling package's file measures
   as `../zorphy_migrator/lib/src/cli.dart` while this package's measures as
   `lib/src/cli.dart`. The registry (`zorphy/mutation-sweep-backlog.txt`) names
   both as `<pkg>/lib/src/…`. A row whose spelling does not match the registry
   key is a row the selection reads as mass 0 — and 0 sorts FIRST. That turned a
   "zero-mutant" batch into 250 real mutants, a sweep that outlived the job's
   90-minute timeout on every run, so the workflow could never go green.

2. ABSENCE. A file the census never reported is not a file with zero mutants. It
   is a file we did not measure, and guessing 0 puts it at the front of the
   queue blind. It is skipped instead; the registry keeps it for the next pass.

The selection itself is the ratchet's documented order: ascending mass (cheapest
first, so a promotion is the smallest reviewable diff), never more than
`--max-files`, and never past `--budget` mutants once the batch has a file in it.

Usage:
  python3 scripts/mutation_ratchet_batch.py --registry <path> --budget <n>
      --max-files <n> --weights <pkg>=<census-file> [--weights <pkg>=<file> ...]

Output is `<mutants>\\t<registry path>` per selected file, ascending — the batch
file `mutation_ratchet.sh` reads. An empty backlog, or a backlog where nothing
was measured, prints nothing and exits 0 (nothing to promote is not a failure).

Exit codes: 0 = a batch was computed (possibly empty), 2 = usage error.
"""

from __future__ import annotations

import argparse
import sys


class CensusError(Exception):
    """A census table that cannot be read as mutant counts."""


def registry_key(package: str, measured: str) -> str:
    """Return the registry spelling of a path the census measured.

    The census emits a sibling package's files as `../<pkg>/lib/…`; the registry
    names them `<pkg>/lib/…`. Prefix the package name only when the measured
    path does not already carry it — prefixing unconditionally produced
    `<pkg>/<pkg>/lib/…`, which is the bug that read every sibling package's mass
    as 0 (zorphy#836).
    """
    path = measured
    if path.startswith("../"):
        path = path[3:]
    elif path.startswith("./"):
        path = path[2:]
    if not path.startswith(package + "/"):
        path = package + "/" + path
    return path


def read_census(path: str, package: str, mass: dict[str, int]) -> None:
    try:
        handle = open(path, encoding="utf-8")
    except OSError as error:
        raise CensusError("%s: %s" % (path, error)) from error
    with handle:
        for line in handle:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split()
            if len(parts) != 2:
                continue
            measured, count = parts
            try:
                mass[registry_key(package, measured)] = int(count)
            except ValueError:
                raise CensusError(
                    "%s: not a mutant count: %r" % (path, count)
                ) from None


def registry_paths(path: str) -> list[str]:
    paths = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if not line.strip() or line.startswith("#"):
                continue
            paths.append(line.split("\t")[0].strip())
    return paths


def select(
    mass: dict[str, int], paths: list[str], budget: int, max_files: int
) -> list[tuple[int, str]]:
    # Cheapest first. A file the census never measured is not a candidate at
    # all — see the module docstring.
    order = sorted(
        ((mass[path], path) for path in paths if path in mass),
        key=lambda entry: (entry[0], entry[1]),
    )
    batch: list[tuple[int, str]] = []
    total = 0
    for count, path in order:
        if len(batch) >= max_files:
            break
        # The first file is always taken: with nothing in the batch there is
        # nothing to promote, and the cheapest registered file is the smallest
        # batch the backlog can offer even when it alone exceeds the budget.
        if batch and total + count > budget:
            continue
        batch.append((count, path))
        total += count
    return batch


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(
        description="Choose the mutation ratchet's next batch."
    )
    parser.add_argument("--registry", required=True, help="mutation-sweep-backlog.txt")
    parser.add_argument("--budget", type=int, required=True, help="mutants allowed")
    parser.add_argument("--max-files", type=int, required=True, help="files allowed")
    parser.add_argument(
        "--weights",
        action="append",
        default=[],
        metavar="PKG=FILE",
        help="a package's census file, repeatable",
    )
    args = parser.parse_args(argv)

    mass: dict[str, int] = {}
    for spec in args.weights:
        package, _, path = spec.partition("=")
        if not package or not path:
            print(
                "mutation_ratchet_batch: --weights wants <pkg>=<file>, "
                "not: %s" % spec,
                file=sys.stderr,
            )
            return 2
        try:
            read_census(path, package, mass)
        except CensusError as error:
            print("mutation_ratchet_batch: %s" % error, file=sys.stderr)
            return 2

    paths = registry_paths(args.registry)
    unmeasured = [path for path in paths if path not in mass]
    if unmeasured:
        print(
            "mutation_ratchet_batch: %d registry entr%s unmeasured, skipped: %s"
            % (
                len(unmeasured),
                "y" if len(unmeasured) == 1 else "ies",
                ", ".join(unmeasured),
            ),
            file=sys.stderr,
        )
    for count, path in select(mass, paths, args.budget, args.max_files):
        print("%d\t%s" % (count, path))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
