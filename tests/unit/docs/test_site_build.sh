#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# doc.dotfiles.io is built by tools/docs/build-site.sh with ssg and the
# vendored Opensource theme (the docs pages, the landing page and the manual under
# /manual/). With ssg installed this builds the site and checks what the
# published artefact actually contains:
#
#   * one page per docs/_toc.yml entry, plus the landing page and the manual;
#   * the landing page has the theme's hero, doc pages the menu of docs/_toc.yml;
#   * every page loads the theme's stylesheet and nothing from MkDocs;
#   * no MkDocs-only markup survives into the HTML;
#   * ssg's injected highlight stylesheet (which follows the OS colour
#     scheme, not the theme toggle) is gone;
#   * each script's SRI hash matches the file it names;
#   * the custom-domain CNAME ships at the root.
#
# Without ssg the checks are skipped with a note.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/config_query.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/site-build.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
SITE="$WORK/site"

if ! command -v "${SSG:-ssg}" >/dev/null 2>&1; then
  test_start "site_build_needs_ssg"
  test_skip "ssg is not installed"
  echo ""
  print_summary
  exit 0
fi

rc=0
bash "$REPO_ROOT/tools/docs/build-site.sh" --out "$SITE" >"$WORK/build.log" 2>&1 || rc=$?

test_start "site_builds_and_every_link_resolves"
assert_equals "0" "$rc" "build-site.sh succeeds, including the whole-site link check ($(tail -1 "$WORK/build.log"))"

test_start "site_publishes_the_registry_index"
# `dot cli list --available` fetches https://doc.dotfiles.io/registry.json; the site must ship it.
assert_equals "$(cksum <"$REPO_ROOT/docs/registry.json")" "$(cksum <"$SITE/registry.json" 2>/dev/null)" "registry.json at the site root"
for f in "$REPO_ROOT"/docs/registry/modules/*.tar.gz; do
  assert_equals "$(cksum <"$f")" "$(cksum <"$SITE/registry/modules/${f##*/}" 2>/dev/null)" "registry/modules/${f##*/}: the archive the index pins, as committed"
done

test_start "site_has_one_page_per_toc_entry"
toc_n="$(config_query "$REPO_ROOT/docs/_toc.yml" 'sum(len(s["files"]) for s in d["sections"])')"
manual_n="$(find "$SITE/manual" -name index.html | wc -l | tr -d ' ')"
all_n="$(find "$SITE" -name index.html | wc -l | tr -d ' ')"
moved_n="$(find "$SITE" -name index.html -exec grep -l 'http-equiv="refresh"' {} + | wc -l | tr -d ' ')"
assert_equals "$((toc_n + 1 + manual_n + moved_n))" "$all_n" "toc pages + landing + manual pages + moved pages"

test_start "site_leads_from_a_moved_page_to_the_new_one"
assert_file_contains "$SITE/architecture/ARCHITECTURE/index.html" 'content="0; url=https://doc.dotfiles.io/ARCHITECTURE/"' "an old link still works"
assert_equals "0" "$(grep -c 'architecture/ARCHITECTURE/' "$SITE/sitemap.xml")" "and is not on the map"

test_start "site_pages_name_their_author_and_how_they_are_made"
assert_file_contains "$SITE/guides/INSTALL/index.html" 'rel="author">Sebastien Rousseau</a>' "who wrote it"
assert_file_contains "$SITE/guides/INSTALL/index.html" 'href="/how-these-pages-are-made/"' "and how"
assert_file_contains "$SITE/manual/04-cookbook/03-faq/index.html" '"@type": "FAQPage"' "a page of questions says so to search engines"

test_start "site_landing_uses_the_theme"
assert_file_contains "$SITE/index.html" 'class="os-hero"' "the landing page has the theme's hero"

test_start "site_doc_pages_have_the_menu"
assert_equals "1" "$(grep -o '<details open><summary>' "$SITE/guides/INSTALL/index.html" | wc -l | tr -d ' ')" "the group of the page is open, and no other"

test_start "site_doc_page_marks_itself_current"
assert_file_contains "$SITE/guides/INSTALL/index.html" 'aria-current="page">Install<' "the side nav marks the current page"

test_start "site_every_page_loads_the_styles"
missing="$(find "$SITE" -name index.html -exec grep -L 'href="[^"]*styles\.[0-9a-f]*\.css"' {} + | while read -r page; do grep -q 'http-equiv="refresh"' "$page" || echo "$page"; done | wc -l | tr -d ' ')"
assert_equals "0" "$missing" "every page links the fingerprinted stylesheet"

test_start "site_wears_the_colours_of_the_family"
sheet="$(find "$SITE" -maxdepth 1 -name 'styles.*.css')"
paper="$(cd "$REPO_ROOT/lib/dot" && python3 -B -c 'from colour import web; print(web.page("light")["bg"])')"
assert_equals "yes" "$(grep -qi -- "--bg: *$paper" "$sheet" && echo yes)" "the page's ground, $paper, is in the published stylesheet"

test_start "site_has_no_mkdocs_leftovers"
# Outside code blocks: an article that quotes MkDocs markup as an example
# is content, not a leftover.
leftovers="$(
  python3 - "$SITE" <<'PY'
import re, sys
from pathlib import Path
hits = []
for page in Path(sys.argv[1]).rglob("index.html"):
    text = re.sub(r"<pre.*?</pre>|<code.*?</code>", "", page.read_text(), flags=re.S)
    if re.search(r":material-[a-z-]+:|grid cards|md-typeset|assets/stylesheets/main\.", text):
        hits.append(page)
print(len(hits))
PY
)"
assert_equals "0" "$leftovers" "no MkDocs icons, card grids or Material stylesheets in the HTML"

test_start "site_drops_the_os_scheme_highlight_sheet"
hl="$( (
  grep -rl 'highlight\.css' "$SITE" --include=index.html
  find "$SITE" -name 'highlight*.css'
) | wc -l | tr -d ' ')"
assert_equals "0" "$hl" "no highlight stylesheet link or file"

test_start "site_sri_hashes_match_their_files"
sri="$(
  python3 - "$SITE" <<'PY'
import base64, hashlib, re, sys
from pathlib import Path
site = Path(sys.argv[1])
bad = set()
for page in site.rglob("index.html"):
    for src, algo, digest in re.findall(r'<script src="([^"]+)" integrity="(sha\d+)-([^"]+)"', page.read_text()):
        f = site / src.lstrip("/")
        want = base64.b64encode(hashlib.new(algo, f.read_bytes()).digest()).decode() if f.is_file() else None
        if want != digest:
            bad.add(src)
print(",".join(sorted(bad)) or "ok")
PY
)"
assert_equals "ok" "$sri" "every script's integrity attribute matches the file"

test_start "site_ships_the_cname"
assert_equals "doc.dotfiles.io" "$(tr -d '[:space:]' <"$SITE/CNAME" 2>/dev/null)" "custom domain at the root"

test_start "site_ships_a_favicon_ico"
# Browsers and crawlers request /favicon.ico whatever the page links; a
# missing one is a 404 that Search Console reports against the site.
favicon="missing"
if [[ -s "$SITE/favicon.ico" ]]; then
  favicon="differs"
  [[ "$(cksum <"$REPO_ROOT/docs/site/layouts/favicon.ico")" != "$(cksum <"$SITE/favicon.ico")" ]] || favicon="ours"
fi
assert_equals "ours" "$favicon" "our favicon.ico at the root"

test_start "site_sitemap_lists_every_canonical_page"
# robots.txt names /sitemap.xml: it lists every page once, by its own
# canonical URL, and nothing that is not a page in the build.
sitemap="$(
  python3 - "$SITE" <<'PY'
import re, sys
from pathlib import Path
site = Path(sys.argv[1])
base = "https://doc.dotfiles.io/"
locs = re.findall(r"<loc>([^<]+)</loc>", (site / "sitemap.xml").read_text())
canon = set()
for p in site.rglob("*.html"):
    if 'http-equiv="refresh"' in p.read_text():
        continue
    m = re.search(r'<link rel="canonical" href="([^"]+)"', p.read_text())
    if m:
        canon.add(m.group(1))
def page(url):
    if not url.startswith(base):
        return False
    path = url[len(base):]
    target = site / path / "index.html" if path in ("",) or path.endswith("/") else site / path
    return target.is_file()
missing = [u for u in locs if not page(u)]
print(f"{len(locs)}/{len(set(locs) & canon)}/{len(missing)}")
PY
)"
pages_n="$(($(find "$SITE" -name "*.html" | wc -l) - moved_n))"
assert_equals "$pages_n/$pages_n/0" "$sitemap" "sitemap: every page once, by canonical URL, none missing"

test_start "site_has_no_per_page_sitemaps"
# ssg writes a sitemap.xml, news-sitemap.xml and robots.txt beside every
# page; only the root robots.txt and sitemap.xml mean anything to a crawler.
stray="$(find "$SITE" \( -name sitemap.xml -o -name robots.txt -o -name news-sitemap.xml \) \
  ! -path "$SITE/sitemap.xml" ! -path "$SITE/robots.txt" | wc -l | tr -d ' ')"
assert_equals "0" "$stray" "no nested sitemap.xml, news-sitemap.xml or robots.txt"

echo ""
print_summary
