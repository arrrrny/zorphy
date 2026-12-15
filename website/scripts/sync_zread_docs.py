#!/usr/bin/env python3
"""Sync the zread wiki into the Astro + Starlight docs site.

The wiki is generated output: `zread generate` writes it locally under
./.zread/wiki/ and it is never committed. When it is absent the sync clears
stale generated pages and exits 0, so the guides still build.

zread writes Markdown + a wiki.json TOC under ./.zread/wiki/. Starlight wants
Markdown with frontmatter in website/src/content/docs/ plus a sidebar:

  ./.zread/wiki/current                  -> active version (path like versions/<id>)
  ./.zread/wiki/<version>/wiki.json      -> TOC {id, pages:[{slug,title,file,section,group,level}]}
  ./.zread/wiki/<version>/<file>.md      -> page markdown

Outputs (under website/src/content/):
  docs/wiki/<slug>.md  -> page markdown + generated frontmatter
  sidebar-wiki.json    -> grouped Starlight sidebar derived from section/group

Hand-written guides live in docs/guides/ and are committed, never generated.

Link rewriting (so nothing breaks under a base path or off-host):
  ](slug)               -> ](/<base>/wiki/<slug>/)  cross-page navigation
                          (base-aware absolute: resolves the same with or
                          without a trailing slash on the current page)
  ](path/to/file#Lx-Ly) -> GitHub blob URL         repo-source citations
  http(s)/mailto/#...   -> left untouched

Run from anywhere; paths are resolved relative to this file. Requires no deps.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

# website/scripts/ -> repo root is three levels up (zikzak's script sits at
# <root>/scripts/, this one at <root>/website/scripts/).
ROOT = Path(__file__).resolve().parent.parent.parent
WIKI_DIR = ROOT / ".zread" / "wiki"
CONTENT_DIR = ROOT / "website" / "src" / "content"
DOCS_DIR = CONTENT_DIR / "docs" / "wiki"

REPO = os.environ.get("SITE_REPO", "arrrrny/zorphy")
REF = os.environ.get("SITE_REF", "master")
# The zread CLI that generates ./.zread/wiki (never committed).
ZREAD = os.environ.get("ZREAD_BIN", "zread")
# Starlight `base` (astro.config.mjs SITE_BASE_URL, default /zorphy/). Sibling
# wiki links are emitted base-aware so they resolve under the deployed subpath.
BASE = os.environ.get("SITE_BASE_URL", "/zorphy/")

LINK_RE = re.compile(r"\]\(([^)]+)\)")
SCHEME_RE = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")


def base_path() -> str:
    """The Starlight base as a normalized `/segment/` path (leading + trailing slash)."""
    base = BASE.strip()
    if not base.startswith("/"):
        base = "/" + base
    if not base.endswith("/"):
        base += "/"
    return base


def active_version() -> str:
    # `current` holds a path relative to .zread/wiki, e.g. "versions/2026-...".
    return (WIKI_DIR / "current").read_text().strip()


def rewrite(match: re.Match, slugs: set[str]) -> str:
    target = match.group(1).strip()
    dest, sep, frag = target.partition("#")
    if not dest:
        return match.group(0)
    if SCHEME_RE.match(dest) or dest.startswith("//"):
        return match.group(0)
    if dest in slugs:
        # Sibling wiki page: a base-aware absolute path resolves correctly both
        # on a trailing-slash URL (/<base>/wiki/overview/) and without one.
        return f"]({base_path()}wiki/{dest}/{sep}{frag})"
    # Repo-source citation. Map sources this site no longer ships (the retired
    # Docusaurus `website/docs/*.mdx` tree) onto the file that replaced them, so
    # the blob URL points at a path that exists at SITE_REF instead of 404ing.
    dest = _remap_citation(dest)
    blob = f"https://github.com/{REPO}/blob/{REF}/{dest}"
    return f"]({blob}{sep}{frag})"


# Retired Docusaurus sources -> the guide that replaced them (zorphy #543).
# Keys are matched by suffix so a leading path on the citation still resolves.
_REMOVED_DOC_SOURCES = {
    "website/docs/intro.mdx": "website/src/content/docs/guides/intro.md",
    "website/docs/migrating-from-freezed.mdx": (
        "website/src/content/docs/guides/migrating-from-freezed.md"
    ),
}


def _remap_citation(dest: str) -> str:
    for removed, replacement in _REMOVED_DOC_SOURCES.items():
        if dest == removed or dest.endswith("/" + removed):
            return replacement
    return dest


def frontmatter(title: str, order: int) -> str:
    # JSON-quoted title is valid YAML and safe against colons/quotes in titles.
    return f"---\ntitle: {json.dumps(title)}\nsidebar:\n  order: {order}\n---\n"


def build_sidebar(pages: list[dict]) -> list[dict]:
    """Group pages by section, then by group within a section (page order kept)."""
    sidebar: list[dict] = []
    for p in pages:
        sec = p.get("section") or "Wiki"
        if not sidebar or sidebar[-1].get("_sec") != sec:
            sidebar.append({"_sec": sec, "label": sec, "items": []})
        sidebar[-1]["items"].append(p)

    out: list[dict] = []
    for sec in sidebar:
        items: list[dict] = []
        groups: list[dict] = []
        for p in sec["items"]:
            g = p.get("group") or ""
            if not groups or groups[-1]["_g"] != g:
                groups.append({"_g": g, "items": []})
            groups[-1]["items"].append(p)
        for g in groups:
            if g["_g"]:
                items.append(
                    {
                        "label": g["_g"],
                        "items": [
                            {"label": p["title"], "link": f"/wiki/{p['slug']}/"}
                            for p in g["items"]
                        ],
                    }
                )
            else:
                items.extend(
                    {"label": p["title"], "link": f"/wiki/{p['slug']}/"}
                    for p in g["items"]
                )
        out.append({"label": sec["label"], "items": items})
    return out


def generate_wiki() -> int:
    """Regenerate the wiki with the zread CLI when it is installed.

    `zread generate --stdio --yes` writes ./.zread/wiki (git-ignored). A host
    without the CLI is not an error: the caller falls back to whatever snapshot
    exists, or to Guides-only.
    """
    zread = shutil.which(ZREAD)
    if zread is None:
        sys.stdout.write(
            f"No `{ZREAD}` on PATH — skipping wiki generation; syncing any "
            "existing snapshot.\n"
        )
        return 0
    # Resolve the executable BEFORE the child gets a different cwd: with a
    # relative ZREAD_BIN (or a relative PATH entry) `which` resolves against
    # this process's directory, while subprocess.run would resolve the same
    # name against cwd=ROOT.
    zread = os.path.abspath(zread)
    sys.stdout.write(f"Generating the zread wiki with `{zread} generate --stdio`…\n")
    # `--yes` starts generation without waiting at the select_action gate, and
    # closed stdin keeps a failed-page retry/skip prompt from blocking the build.
    return subprocess.run(
        [zread, "generate", "--stdio", "--yes"],
        cwd=ROOT,
        stdin=subprocess.DEVNULL,
    ).returncode


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--generate",
        action="store_true",
        help="run `zread generate --stdio` first when the zread CLI is on PATH",
    )
    parser.add_argument(
        "--require-wiki",
        action="store_true",
        help="fail (exit 2) when no wiki snapshot is present instead of "
        "building Guides-only",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    if args.generate:
        rc = generate_wiki()
        if rc != 0:
            return rc
    try:
        version = active_version()
    except FileNotFoundError:
        version = ""
    wiki_json = WIKI_DIR / version / "wiki.json"
    if not version or not wiki_json.is_file():
        # The wiki snapshot is generated output, not shipped source: when it is
        # not checked out (it lives under the git-ignored versions/ tree), the
        # guides still build. Clear any stale generated wiki pages so the site
        # never serves content from an older local sync.
        for old in DOCS_DIR.glob("*.md"):
            old.unlink()
        sidebar_path = CONTENT_DIR / "sidebar-wiki.json"
        if sidebar_path.exists():
            sidebar_path.unlink()
        where = WIKI_DIR / (version or "current")
        if args.require_wiki:
            sys.stderr.write(
                f"No zread wiki at {where} and --require-wiki was passed. "
                "Generate it with `zread generate` (or drop the flag to build "
                "Guides-only).\n"
            )
            return 2
        sys.stdout.write(
            f"No zread wiki at {where} — skipping "
            "wiki sync; the guides still build. Regenerate it locally with "
            "`zread generate`.\n"
        )
        return 0
    toc = json.loads(wiki_json.read_text())
    pages = toc["pages"]
    slugs = {p["slug"] for p in pages}

    DOCS_DIR.mkdir(parents=True, exist_ok=True)
    for old in DOCS_DIR.glob("*.md"):
        old.unlink()

    for order, p in enumerate(pages, start=1):
        md = (WIKI_DIR / version / p["file"]).read_text()
        md = LINK_RE.sub(lambda m: rewrite(m, slugs), md)
        (DOCS_DIR / f"{p['slug']}.md").write_text(frontmatter(p["title"], order) + md)

    sidebar = build_sidebar(pages)
    (CONTENT_DIR / "sidebar-wiki.json").write_text(json.dumps(sidebar, indent=2))

    sys.stdout.write(
        f"Synced {len(pages)} wiki pages (version {toc['id']}) -> {DOCS_DIR}\n"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
