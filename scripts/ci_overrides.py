#!/usr/bin/env python3
"""Merge `dependency_overrides` entries into a `pubspec_overrides.yaml`.

CI uses this instead of writing the file with `>` (issue #837).

`zorphy/pubspec_overrides.yaml` is TRACKED, and it carries a dev-only path
override for `zorphy_annotation` (the runtime tests `dart run` a composed
program that must see the in-repo annotation source, not the published one).
The gate used to be pinned here too, as a git ref, while 0.7.0 was blocked on
pub.dev's publish limit; it is a hosted `^0.9.0` dependency now. Every job
that needed a local path or a different `analyzer` used to rewrite the whole
file:

    printf 'dependency_overrides:\\n  zorphy_annotation:\\n ...' \\
      > pubspec_overrides.yaml

which threw the gate pin away, and the next `dart pub get` failed with

    Because zorphy depends on zuraffa_mutation_gate ^0.7.0 which doesn't match
    any versions, version solving failed.

so `analyze`, `test` and `analyzer_compat` went red on every pull request. The
same failure was worked around by hand once already (issue #164: the
`zorphy_annotation` path entry had to be repeated at every call site) — an entry
that has to be repeated is an entry that will be forgotten, so the entries are
merged here instead of replaced.

Usage:

    python3 scripts/ci_overrides.py zorphy/pubspec_overrides.yaml <<'EOF'
    analyzer: ^14.0.0
    EOF

Every entry on stdin is written into the `dependency_overrides` section,
replacing an entry of the same name and leaving every other entry (and every
comment in the file) untouched. Entries arrive at the top level of the heredoc
(`key:` at column 0) and are re-indented under `dependency_overrides:`.
"""

from __future__ import annotations

import re
import sys

HEADER = "dependency_overrides:"
_KEY = re.compile(r"^[A-Za-z0-9_]+:")
_ENTRY = re.compile(r"^  ([A-Za-z0-9_]+):")


def split_entries(
    section: list[str],
) -> tuple[list[str], list[tuple[str, list[str]]], list[str]]:
    """Split the body of a `dependency_overrides` section into entries.

    A comment block belongs to the entry that follows it, not to the one before,
    so replacing an entry carries its own commentary and leaves its neighbour's
    alone. Returns the lines that precede the first entry, every `(key, lines)`
    entry in file order, and any comment block left at the end of the section.
    """
    leading: list[str] = []
    entries: list[tuple[str, list[str]]] = []
    pending: list[str] = []
    for line in section:
        match = _ENTRY.match(line)
        if match:
            entries.append((match.group(1), pending + [line]))
            pending = []
        elif line.startswith("    ") or (entries and not line.strip()):
            # A continuation of the current entry's value, or the blank line
            # that separates it from the next comment block.
            if entries:
                entries[-1][1].append(line)
            else:
                pending.append(line)
        else:
            pending.append(line)
    trailing = pending
    if not entries:
        leading, trailing = pending, []
    return leading, entries, trailing


def parse_incoming(raw: str) -> list[tuple[str, list[str]]]:
    """Parse top-level `key:` blocks from stdin into entries indented by two."""
    entries: list[tuple[str, list[str]]] = []
    for line in raw.splitlines():
        if not line.strip():
            continue
        if _KEY.match(line):
            entries.append((line.split(":", 1)[0], ["  " + line]))
        elif entries:
            entries[-1][1].append("  " + line)
        else:
            raise SystemExit(
                f"ci_overrides: {line!r} does not belong to an override entry",
            )
    return entries


def main() -> int:
    if len(sys.argv) != 2:
        print(
            "usage: ci_overrides.py <pubspec_overrides.yaml> "
            "< override entries",
            file=sys.stderr,
        )
        return 2

    target = sys.argv[1]
    incoming = parse_incoming(sys.stdin.read())
    if not incoming:
        print("ci_overrides: no entries on stdin, nothing to merge", file=sys.stderr)
        return 2

    try:
        with open(target, encoding="utf-8") as handle:
            existing = handle.read().splitlines()
    except FileNotFoundError:
        existing = []

    # Everything before `dependency_overrides:` is a header the file owns
    # (comments, and `resolution:` in principle); everything after the section
    # ends at the next top-level key is a tail that must survive verbatim.
    start = next(
        (index for index, line in enumerate(existing) if line.rstrip() == HEADER),
        None,
    )
    if start is None:
        prefix, section, tail, needs_header = existing, [], [], True
    else:
        prefix = existing[: start + 1]
        needs_header = False
        section = []
        tail = []
        for line in existing[start + 1 :]:
            if _KEY.match(line):
                tail.append(line)
            elif tail:
                tail.append(line)
            else:
                section.append(line)

    leading, entries, trailing = split_entries(section)
    order = [key for key, _ in entries]
    blocks = {key: lines for key, lines in entries}
    for key, lines in incoming:
        if key not in blocks:
            order.append(key)
        blocks[key] = lines

    merged = list(prefix)
    if needs_header:
        merged.append(HEADER)
    merged.extend(leading)
    for key in order:
        merged.extend(blocks[key])
    merged.extend(trailing)
    merged.extend(tail)

    with open(target, "w", encoding="utf-8") as handle:
        handle.write("\n".join(merged).rstrip("\n") + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
