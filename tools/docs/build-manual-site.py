#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Prepare and finalise the web manual built by ssg with the Opensource theme.

ssg's template engine substitutes `{{field}}` values from front matter and
has no loops, so everything that depends on the manual's structure — the
grouped side navigation, the "On this page" list, breadcrumbs and prev/next —
is computed here from docs/manual/_toc.yml and written into each page's
front matter.

  prepare  <manual-src> <content-out> <base-path>
      Write one ssg content file per manual page, with links between
      chapters rewritten to their published URLs.

  prepare-site <docs-src> <content-out>
      The same for the whole documentation site (doc.dotfiles.io/): the
      pages listed in docs/_toc.yml with the doc layout, and docs/index.md
      with the landing layout. Links into docs/manual/ point at /manual/.

  finalize <site-out> <base-path>
      ssg renders Markdown without heading ids. Add them with the same slug
      rule `prepare` used for the contents list, then fail if any internal
      link or in-page fragment does not resolve.

Standard library only.
"""

from __future__ import annotations

import html
import json
import re
import sys
import unicodedata
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path, PurePosixPath

sys.path.insert(0, str(Path(__file__).resolve().parent))
import page_meta  # noqa: E402  (its folder comes first)

REPO_URL = "https://github.com/sebastienrousseau/dotfiles"
DOCS_URL = "https://doc.dotfiles.io/"
AUTHOR_NAME = "Sebastien Rousseau"
AUTHOR_URL = "https://sebastienrousseau.com/"
AUTHOR_ABOUT = f"{AUTHOR_URL}about/"
HOW_WE_WRITE = "/how-these-pages-are-made/"
COPYRIGHT_LICENCE = "Licensed under Apache-2.0 OR MIT."

# ── slugs ────────────────────────────────────────────────────────────────

TAG = re.compile(r"<[^>]+>")


def slug(text: str) -> str:
    """Heading id. Used for both Markdown source and rendered HTML text.

    A dot vanishes, as on GitHub ("0.2.581" is 02581), so that a link to a
    heading works in both places.
    """
    text = TAG.sub("", text)
    text = html.unescape(text)
    text = text.replace("&", " and ")
    for dropped in ("'", "’", "."):
        text = text.replace(dropped, "")
    text = unicodedata.normalize("NFKD", text)
    text = "".join(c for c in text if not unicodedata.combining(c))
    text = re.sub(r"[^a-z0-9]+", "-", text.lower())
    return re.sub(r"-{2,}", "-", text).strip("-")


def unique(base: str, seen: set[str]) -> str:
    candidate, n = base, 2
    while candidate in seen:
        candidate, n = f"{base}-{n}", n + 1
    seen.add(candidate)
    return candidate


# ── table of contents ────────────────────────────────────────────────────


@dataclass
class Page:
    src: Path  # absolute source path
    rel: PurePosixPath  # path relative to docs/manual
    group: str  # "" for ungrouped pages
    url: str = ""  # path under base, "" for the landing page
    headline: str = ""
    lead: str = ""
    body: str = ""
    toc: list[tuple[str, str]] = field(default_factory=list)


def parse_toc(path: Path) -> list[tuple[str, str]]:
    """Return [(group, relative file)] in reading order from _toc.yml.

    The file is a fixed, simple shape (sections of `file:` or
    `group:`/`prefix:`/`files:`), so a line parser avoids a YAML dependency.
    """
    entries: list[tuple[str, str]] = []
    group = prefix = ""
    in_files = False
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].rstrip()
        if not line.strip():
            continue
        stripped = line.strip()
        value = lambda s: s.split(":", 1)[1].strip().strip('"')
        if stripped.startswith("- file:"):
            group, prefix, in_files = "", "", False
            entries.append(("", value(stripped[2:])))
        elif stripped.startswith("- group:"):
            group, prefix, in_files = value(stripped[2:]), "", False
        elif stripped.startswith("prefix:") and group:
            prefix = value(stripped)
        elif stripped == "files:" and group:
            in_files = True
        elif in_files and stripped.startswith("- "):
            name = stripped[2:].strip()
            entries.append((group, f"{prefix}/{name}" if prefix else name))
    return entries


# ── Markdown shaping ─────────────────────────────────────────────────────

FRONT_MATTER = re.compile(r"\A---\n.*?\n---\n", re.DOTALL)
FENCE = re.compile(r"^(```|~~~)")
LIQUID_RAW = re.compile(r"^[ \t]*\{%-?\s*(?:end)?raw\s*-?%\}[ \t]*\n?", re.MULTILINE)
# ssg's code-highlighting stylesheet link: "/highlight.css" (0.0.63), or its
# fingerprinted file name with integrity and crossorigin attributes (0.0.69).
HIGHLIGHT_LINK = re.compile(
    r'\s*<link rel="stylesheet" href="/highlight(?:\.[0-9a-f]+)?\.css"[^>]*>'
)
LEADING_COMMENTS = re.compile(r"\A(?:\s*<!--.*?-->)+\s*", re.DOTALL)
MD_LINK = re.compile(r"(?<!!)\[([^\]]*)\]\(([^)\s]+)(\s+\"[^\"]*\")?\)")


def strip_inline(text: str) -> str:
    text = MD_LINK.sub(lambda m: m.group(1), text)
    return re.sub(r"[`*]", "", text).strip()


def split_page(text: str) -> tuple[str, str, str]:
    """Return (headline, lead, body) with the H1 and a plain first paragraph
    moved out of the body: the doc layout renders both itself."""
    text = FRONT_MATTER.sub("", text, count=1)
    # Jekyll-era `{% raw %}` guards around Go-template examples mean nothing
    # to ssg; they would render as literal text.
    text = LIQUID_RAW.sub("", text).lstrip("\n")
    # Leading HTML comments (SPDX and copyright headers) precede the title
    # in most docs pages; they are not content.
    text = LEADING_COMMENTS.sub("", text)
    lines = text.splitlines()
    headline = ""
    if lines and lines[0].startswith("# "):
        headline = strip_inline(lines[0][2:])
        lines = lines[1:]
    while lines and not lines[0].strip():
        lines.pop(0)
    lead_lines: list[str] = []
    if lines and not re.match(r"^\s*([#>|\-*+`~<]|\d+\.|!\[)", lines[0]):
        while lines and lines[0].strip():
            lead_lines.append(lines.pop(0))
    lead = " ".join(line.strip() for line in lead_lines)
    return headline, lead, "\n".join(lines).strip() + "\n"


def headings(body: str) -> list[tuple[str, str]]:
    """H2 headings outside code fences, as (text, id)."""
    out: list[tuple[str, str]] = []
    seen: set[str] = set()
    fenced = False
    for line in body.splitlines():
        if FENCE.match(line.strip()):
            fenced = not fenced
            continue
        if not fenced and line.startswith("## "):
            text = strip_inline(line[3:])
            base = slug(text)
            if base:
                out.append((text, unique(base, seen)))
    return out


def sub_links(body: str, repl) -> str:
    """BODY with REPL applied to its links, except in code blocks.

    A link's text may wrap, so a paragraph is rewritten as a whole.
    """
    out, paragraph, fenced = [], [], False
    for line in [*body.splitlines(), ""]:
        fence = FENCE.match(line.strip())
        if not (fenced or fence) and line.strip():
            paragraph.append(line)
            continue
        if paragraph:
            out.append(MD_LINK.sub(repl, "\n".join(paragraph)))
            paragraph = []
        fenced = fenced != bool(fence)
        out.append(line)
    return "\n".join(out[:-1]) + "\n"


def rewrite_links(
    page: Page,
    pages: dict[PurePosixPath, Page],
    base: str,
    manual_root: Path,
    repo_root: Path,
    elsewhere=None,
) -> str:
    """Point chapter links at published URLs and repo links at GitHub."""

    def repl(m: re.Match[str]) -> str:
        label, target, title = m.group(1), m.group(2), m.group(3) or ""
        if re.match(r"^[a-z][a-z0-9+.-]*:|^#|^/", target):
            return m.group(0)
        path_part, _, frag = target.partition("#")
        resolved = (page.src.parent / path_part).resolve()
        try:
            rel = PurePosixPath(resolved.relative_to(manual_root).as_posix())
        except ValueError:
            rel = None
        if rel is not None and rel in pages:
            url = base + pages[rel].url
        elif rel is not None and elsewhere and (hit := elsewhere(rel)):
            url = hit
        else:
            try:
                repo_rel = resolved.relative_to(repo_root).as_posix()
            except ValueError:
                return m.group(0)
            kind = "tree" if resolved.is_dir() else "blob"
            url = f"{REPO_URL}/{kind}/main/{repo_rel}"
        if frag:
            url += "#" + frag
        return f"[{label}]({url}{title})"

    return sub_links(page.body, repl)


# ── HTML fragments carried in front matter ───────────────────────────────


def link(href: str, text: str, current: bool = False, cls: str = "") -> str:
    attrs = f' class="{cls}"' if cls else ""
    if current:
        attrs += ' aria-current="page"'
    return f'<a href="{html.escape(href)}"{attrs}>{html.escape(text)}</a>'


def side_nav(order: list[Page], current: Page, base: str) -> str:
    blocks: list[tuple[str, list[Page]]] = []
    for p in order:
        if p.group:
            name = p.group
        elif not p.url or p.rel.name.startswith("00-"):
            name = "Start"
        else:
            name = "Indexes"
        if not blocks or blocks[-1][0] != name:
            blocks.append((name, []))
        blocks[-1][1].append(p)
    parts = []
    for name, members in blocks:
        items = "".join(
            f"<li>{link(base + p.url, p.headline if p.url else 'Overview', p is current)}</li>"
            for p in members
        )
        shown = " open" if current in members else ""
        parts.append(f"<details{shown}><summary>{html.escape(name)}</summary><ul>{items}</ul></details>")
    return "".join(parts)


def contents(p: Page) -> str:
    """The headings of a page, closed; nothing for a page of one part."""
    if len(p.toc) < 2:
        return ""
    items = "".join(f'<li><a href="#{anchor_id}">{html.escape(text)}</a></li>' for text, anchor_id in p.toc)
    return (
        '<details class="faq-item docs-contents"><summary>On this page</summary>'
        f'<div class="faq-answer"><ul>{items}</ul></div></details>'
    )


def pager(prev: Page | None, nxt: Page | None, base: str) -> str:
    out = []
    for p, cls, label in (
        (prev, "pager-prev", "Previous"),
        (nxt, "pager-next", "Next"),
    ):
        if p is None:
            continue
        out.append(
            f'<a class="pager-link {cls}" href="{html.escape(base + p.url)}">'
            f'<span class="pager-dir">{label}</span>'
            f'<span class="pager-title">{html.escape(p.headline)}</span></a>'
        )
    return "".join(out)


MANUAL = {
    "kind": "manual",
    "name": ".dotfiles Manual",
    "title_suffix": " — .dotfiles Manual",
    "home_title": "The .dotfiles Manual: concepts, tutorials, reference",
    "nav_home": "Manual",
    "label_docs_nav": "Manual chapters",
    "eyebrow": "Manual",
    "describe": "the .dotfiles manual",
    "current": "manual",
}
SITE = {
    "kind": "site",
    "name": ".dotfiles",
    "title_suffix": " — .dotfiles",
    "home_title": ".dotfiles — cross-platform, signed dotfiles",
    "nav_home": "Docs",
    "label_docs_nav": "Documentation",
    "eyebrow": "Docs",
    "describe": ".dotfiles documentation",
    "current": "",
}


def dotfiles_version(repo_root: Path) -> str:
    data = repo_root / "defaults" / ".chezmoidata.toml"
    if data.is_file():
        m = re.search(
            r'^dotfiles_version\s*=\s*"([^"]+)"',
            data.read_text(encoding="utf-8"),
            re.MULTILINE,
        )
        return m.group(1) if m else ""
    return ""


# The top bar and the footer of the theme, with our words and addresses. It has
# room for five links and four columns. The theme puts "/" before a `slug_`, so
# one that starts with "/" names another site: "//dotfiles.io/privacy/".
CHROME = {
    "locale_path": "/",
    "label_features": "Install",
    "slug_features": "guides/INSTALL/",
    "label_docs": "Reference",
    "slug_getting_started": "reference/UTILS/",
    "label_community": "Manual",
    "slug_contribute": "manual/",
    "nav_extra_label": "Changelog",
    "nav_extra_url": f"{REPO_URL}/blob/main/CHANGELOG.md",
    "label_faq": "Security",
    "slug_faqs": "security/SECURITY/",
    "nav_install_label": "Get .dotfiles",
    "nav_install_href": "guides/INSTALL/",
    "nav_repo_label": ".dotfiles source code",
    "footer_tagline": "One configuration for macOS, Linux, WSL and PowerShell, signed and in every shell.",
    "label_getting_started": "Every command",
    "label_command_reference": "Commands and options",
    "slug_documentation": "reference/UTILS/",
    "label_changelog": "Overview",
    "slug_changelog": "overview/",
    "label_about": "Architecture",
    "slug_about": "ARCHITECTURE/",
    "package_label": "Releases",
    "package_url": f"{REPO_URL}/releases",
    "migration_label": "Themes",
    "slug_migration": "reference/THEMES/",
    "label_api_reference": "dotfiles.io",
    "api_url": "https://dotfiles.io/",
    "label_contributing": "The manual",
    "repo_label": "Source code",
    "label_contact": "Help",
    "slug_contact": "guides/TROUBLESHOOTING/",
    "licence_href": "manual/05-appendices/E-license/",
    "slug_security": "security/SECURITY/",
    "slug_terms": "manual/05-appendices/E-license/",
    "label_terms": "Licence",
    "slug_privacy": "/dotfiles.io/privacy/",
    "slug_accessibility": "/dotfiles.io/accessibility/",
    "slug_made_with": "/static-site-generator.com/",
    "app_id": "software",
    "app_name": ".dotfiles",
    "app_description": "Signed, local-first dotfiles with one command for macOS, Linux, WSL and PowerShell.",
    "app_os": "macOS, Linux, Windows",
    "app_language": "Shell",
    "app_license": '["https://spdx.org/licenses/Apache-2.0", "https://spdx.org/licenses/MIT"]',
}


def shared_fields(profile: dict, base: str, root: str, year: str) -> dict:
    """Front matter every page carries: labels, header links, footer."""
    return {
        **CHROME,
        "author": AUTHOR_NAME,
        "language": "en-GB",
        "name": profile["name"],
        "brand_name": profile["name"],
        "base_path": base,
        "site_path": base,
        "site_url": f"{DOCS_URL.rstrip('/')}{base}",
        "root": root,
        "form_origin": "",
        "repo_url": REPO_URL,
        "nav_home": profile["nav_home"],
        "nav_community": "true" if profile["current"] == "manual" else "",
        "favicon_url": f"{base}assets/logo.svg",
        "label_docs_nav": profile["label_docs_nav"],
        "label_crumbs": "Breadcrumb",
        "label_pager": "Page",
        "copyright": f"© 2015–{year} {AUTHOR_NAME}. {COPYRIGHT_LICENCE}",
        # The footer prints the parts apart so it can link the author's
        # name to the author's own site (rel="author"); the feeds keep
        # the plain line.
        "copyright_year": f"2015–{year}",
        "copyright_holder": AUTHOR_NAME,
        "copyright_url": AUTHOR_URL,
        "author_name": AUTHOR_NAME,
        "author_url": AUTHOR_URL,
        "author_same_as": REPO_URL.rsplit("/", 1)[0],
        "licence_note": COPYRIGHT_LICENCE,
    }


def write_content(dest: Path, fm: dict, body: str) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    # JSON strings are valid YAML double-quoted scalars.
    front = "".join(f"{k}: {json.dumps(v, ensure_ascii=False)}\n" for k, v in fm.items())
    dest.write_text(f"---\n{front}---\n\n{body}", encoding="utf-8")


# A page with this many questions as headings is a list of questions.
FEWEST_QUESTIONS = 3
INDEX_NAMES = ("README.md", "index.md")


def page_url(rel: PurePosixPath) -> str:
    """The page's address under the base, "" for the landing page."""
    if rel == PurePosixPath("index.md"):
        return ""
    if rel == PurePosixPath("README.md"):
        return "overview/"
    return str(rel.parent if rel.name in INDEX_NAMES else rel.with_suffix("")) + "/"


def content_file(p: Page) -> PurePosixPath:
    """Where the page's content file goes.

    A section index sits beside the section's own pages, so it is the
    directory's index.md; a file and a directory of the same name collide
    in ssg's output.
    """
    if not p.url:
        return PurePosixPath("index.md")
    if p.rel.name in INDEX_NAMES and p.url != "overview/":
        return PurePosixPath(p.url) / "index.md"
    return PurePosixPath(p.url.rstrip("/") + ".md")


def load_page(p: Page) -> bool:
    """Fill the page in from its source; False when it has no title."""
    p.url = page_url(p.rel)
    p.headline, p.lead, p.body = split_page(p.src.read_text(encoding="utf-8"))
    p.toc = headings(p.body)
    return bool(p.headline)


def crumb_group(order: list[Page], p: Page, base: str) -> str:
    """The group crumb links to the section's first page: a link is also
    what the theme aligns (a bare span sat off the crumb baseline)."""
    if not p.group:
        return ""
    first = next(q for q in order if q.group == p.group)
    return f"<li>{link(base + first.url, p.group)}</li>"


def way_to(order: list[Page], p: Page, base: str, profile: dict) -> list[tuple[str, str]]:
    """The names and addresses from the home page to this one, as the crumbs."""
    home = DOCS_URL.rstrip("/") + base
    trail = [(profile["nav_home"], home)]
    first = next((q for q in order if p.group and q.group == p.group), p)
    if p.group and first is not p:
        trail.append((p.group, home + first.url))
    return [*trail, (p.headline, home + p.url)] if p.url else trail


def told(order: list[Page], p: Page, base: str, profile: dict, day: tuple[str, str]) -> dict:
    """What readers and search engines are told about the page."""
    about = page_meta.description(p.headline, p.lead, p.body, [text for text, _ in p.toc], profile["describe"])
    asked = page_meta.questions(p.body)
    site = DOCS_URL.rstrip("/") + base
    return {
        "title": page_meta.title(p.headline, profile["title_suffix"]) if p.url else profile["home_title"],
        "description": about,
        "date": day[0],
        "byline": page_meta.byline(AUTHOR_NAME, AUTHOR_ABOUT, HOW_WE_WRITE, day),
        "structured": page_meta.structured(
            site + p.url, p.headline, about, day, way_to(order, p, base, profile), asked if len(asked) >= FEWEST_QUESTIONS else [], f"{site}#author"
        ),
    }


def page_fields(
    order: list[Page], i: int, base: str, profile: dict, version: str, common: dict, repo_root: Path, days: dict
) -> dict:
    """The front matter of the i-th page."""
    p = order[i]
    prev = order[i - 1] if i > 0 else None
    nxt = order[i + 1] if i + 1 < len(order) else None
    return {
        "layout": "doc",
        "headline": p.headline,
        "headline_id": slug(p.headline),
        "lead": strip_inline(p.lead),
        "eyebrow": p.group or (profile["eyebrow"] + (f" · v{version}" if version else "")),
        "changefreq": "weekly",
        **common,
        "side_nav": side_nav(order, p, base),
        "crumb_group": crumb_group(order, p, base),
        "pager": pager(prev, nxt, base),
        **told(order, p, base, profile, page_meta.dates_of(days, p.src.relative_to(repo_root).as_posix())),
        "toc": contents(p),
        "edit_url": f"{REPO_URL}/edit/main/{p.src.relative_to(repo_root).as_posix()}",
        "issue_url": f"{REPO_URL}/issues/new",
    }


def build_pages(
    src_root: Path,
    order: list[Page],
    content_out: Path,
    base: str,
    root: str,
    profile: dict,
    repo_root: Path,
    elsewhere=None,
) -> int:
    missing = [str(p.rel) for p in order if not p.src.is_file()]
    if missing:
        print(
            f"{profile['kind']}: _toc.yml names missing files: {', '.join(missing)}",
            file=sys.stderr,
        )
        return 1
    for p in order:
        if not load_page(p):
            print(f"{profile['kind']}: {p.rel} has no '# ' title", file=sys.stderr)
            return 1

    version = dotfiles_version(repo_root)
    pages = {p.rel: p for p in order}
    content_out.mkdir(parents=True, exist_ok=True)
    common = shared_fields(profile, base, root, str(date.today().year))
    days = page_meta.dates(repo_root)
    for i, p in enumerate(order):
        body = rewrite_links(p, pages, base, src_root, repo_root, elsewhere)
        fm = page_fields(order, i, base, profile, version, common, repo_root, days)
        # ssg cannot read a front matter that holds JSON, so it goes with the text.
        write_content(content_out / content_file(p), fm, f"{body}\n{fm.pop('structured')}\n")
    print(f"{profile['kind']}: prepared {len(order)} pages in {content_out}")
    return 0


def prepare(manual_root: Path, content_out: Path, base: str) -> int:
    repo_root = manual_root.parent.parent
    order = [Page(manual_root / "index.md", PurePosixPath("index.md"), "")]
    for group, rel in parse_toc(manual_root / "_toc.yml"):
        order.append(Page(manual_root / rel, PurePosixPath(rel), group))
    return build_pages(manual_root, order, content_out, base, "/", MANUAL, repo_root)


def manual_url(rel: PurePosixPath) -> str | None:
    """Published URL of a docs/manual/ page, for links from the site."""
    if not rel.parts or rel.parts[0] != "manual" or rel.suffix != ".md":
        return None
    inner = PurePosixPath(*rel.parts[1:])
    if inner == PurePosixPath("index.md"):
        return "/manual/"
    return "/manual/" + str(inner.with_suffix("")) + "/"


def prepare_site(docs_root: Path, content_out: Path) -> int:
    """Doc pages from docs/_toc.yml plus the landing page from docs/index.md."""
    repo_root = docs_root.parent
    order = [Page(docs_root / rel, PurePosixPath(rel), group) for group, rel in parse_toc(docs_root / "_toc.yml")]
    rc = build_pages(docs_root, order, content_out, "/", "/", SITE, repo_root, manual_url)
    if rc:
        return rc
    landing = docs_root / "index.md"
    m = FRONT_MATTER.match(landing.read_text(encoding="utf-8"))
    if not m:
        print("site: docs/index.md needs landing front matter", file=sys.stderr)
        return 1
    year = str(date.today().year)
    fm = {
        "layout": "docs-home",
        "title": SITE["home_title"],
        "date": page_meta.dates_of(page_meta.dates(repo_root), "docs/index.md")[0],
        "changefreq": "weekly",
        **shared_fields(SITE, "/", "/", year),
    }
    # The landing page's own fields (hero, cards, facts) are simple
    # `key: "value"` lines; carry them over verbatim, overriding defaults.
    for line in m.group(0).splitlines()[1:-1]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, _, value = line.partition(":")
        value = value.strip()
        fm[key.strip()] = json.loads(value) if value.startswith('"') else value
    write_content(content_out / "index.md", fm, "")
    print(f"site: landing page prepared from {landing}")
    return 0


# ── finalize ─────────────────────────────────────────────────────────────

HEADING = re.compile(r"<(h[2-4])([^>]*)>(.*?)</\1>", re.DOTALL)
ID_ATTR = re.compile(r'\bid\s*=\s*"([^"]*)"')
PROSE = re.compile(
    r'(<div class="docs-body">)(.*?)(</div>\s*<div class="docs-meta">)', re.DOTALL
)
HREF = re.compile(r'\bhref="([^"]*)"')


def anchor(page_html: str) -> str:
    m = PROSE.search(page_html)
    if not m:
        return page_html
    prose = m.group(2)
    seen = set(ID_ATTR.findall(page_html))

    def assign(level: str, text: str) -> str:
        def repl(h: re.Match[str]) -> str:
            if h.group(1) != level or "id=" in h.group(2):
                return h.group(0)
            base = slug(h.group(3))
            if not base:
                return h.group(0)
            return f'<{h.group(1)}{h.group(2)} id="{unique(base, seen)}">{h.group(3)}</{h.group(1)}>'

        return HEADING.sub(repl, text)

    # h2 first, in order, so their ids match the contents list `prepare`
    # built from the Markdown H2s; deeper levels then avoid those ids.
    for level in ("h2", "h3", "h4"):
        prose = assign(level, prose)
    return page_html[: m.start(2)] + prose + page_html[m.end(2) :]


def page_ids(page: Path) -> set[str]:
    return set(ID_ATTR.findall(page.read_text(encoding="utf-8")))


def link_problem(site: Path, base: str, href: str, ids: set[str]) -> str | None:
    """Why a link on a page with these ids does not resolve, or None."""
    if href.startswith("#"):
        dangling = href[1:] and href[1:] not in ids
        return f"dangling fragment {href}" if dangling else None
    if href.startswith("//") or not href.startswith(base):
        return None
    path, _, frag = href[len(base) :].partition("#")
    path = path.split("?", 1)[0]
    target = site / path
    if path == "" or path.endswith("/"):
        target = target / "index.html"
    if not target.is_file():
        return f"broken link {href}"
    if frag and target.suffix == ".html" and frag not in page_ids(target):
        return f"{href} has no #{frag}"
    return None


def link_problems(site: Path, base: str, page: Path) -> list[str]:
    text = page.read_text(encoding="utf-8")
    ids = set(ID_ATTR.findall(text))
    rel = page.relative_to(site).as_posix()
    found = (link_problem(site, base, html.unescape(href), ids) for href in HREF.findall(text))
    return [f"{rel}: {problem}" for problem in found if problem]


def finalize(site: Path, base: str) -> int:
    (site / "CNAME").unlink(missing_ok=True)
    pages = sorted(site.rglob("index.html"))
    # ssg injects a code-highlighting stylesheet: 0.0.63 links it as
    # "/highlight.css", 0.0.69 by its fingerprinted name (either way the link
    # ignores a sub-path base such as /manual/). Its colours follow prefers-color-scheme, not
    # the theme's toggle, so with the OS dark and the page light it paints
    # a dark block under dark text: unreadable. The theme styles code
    # blocks itself, with AAA-checked tokens that follow the toggle, so the
    # injected sheet is dropped rather than re-linked.
    for css in site.glob("highlight*.css"):
        css.unlink()
    for page in pages:
        text = anchor(page.read_text(encoding="utf-8"))
        text = HIGHLIGHT_LINK.sub("", text)
        page.write_text(text, encoding="utf-8")

    problems = [problem for page in pages for problem in link_problems(site, base, page)]
    for p in problems:
        print(f"manual: {p}", file=sys.stderr)
    if problems:
        return 1
    print(f"manual: {len(pages)} pages anchored; all internal links resolve")
    return 0


def main(argv: list[str]) -> int:
    if len(argv) == 4 and argv[0] == "prepare":
        return prepare(Path(argv[1]).resolve(), Path(argv[2]), argv[3])
    if len(argv) == 3 and argv[0] == "prepare-site":
        return prepare_site(Path(argv[1]).resolve(), Path(argv[2]))
    if len(argv) == 3 and argv[0] == "finalize":
        return finalize(Path(argv[1]), argv[2])
    print(__doc__, file=sys.stderr)
    return 64


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
