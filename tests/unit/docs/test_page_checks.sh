#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# What a page tells readers and search engines, and the check that holds
# every built page to docs/site/PUBLISHING.md.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"
CHECK="$REPO_ROOT/tools/docs/check-pages.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# meta EXPRESSION: what page_meta answers.
meta() {
  PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$REPO_ROOT/tools/docs" python3 -c "import page_meta as m; print($1)"
}

# page ADDRESS TITLE [SED]: one good page of a site, changed by SED.
page() {
  mkdir -p "$WORK/site/$1"
  cat >"$WORK/site/$1/index.html" <<HTML
<!doctype html><html><head><title>$2 of the site</title>
<meta name="description" content="$2: a description that is long enough to say what somebody finds on this page.">
<meta name="author" content="A. Writer"><link rel="canonical" href="https://example.org/$1/">
</head><body><h1>$2</h1><h2>Part</h2>
<p>One. Two. Three.</p><img src="a.svg" alt="A" width="1" height="1"><a href="/b/">The other page</a>
<script type="application/ld+json">{"@type": "TechArticle"}</script></body></html>
HTML
  [[ -z "${3:-}" ]] || sed "$3" "$WORK/site/$1/index.html" >"$WORK/changed"
  [[ -z "${3:-}" ]] || mv "$WORK/changed" "$WORK/site/$1/index.html"
}

# judged [ARG...]: the check's words and its status.
judged() { python3 "$CHECK" "$WORK/site" "$@" 2>&1 && echo "status 0" || echo "status 1"; }

# refused NAME SED WORDS: a page changed by SED is refused with WORDS.
refused() {
  test_start "$1"
  page good "A good page"
  page other "Another page" "$2"
  assert_contains "$3" "$(judged)" "the fault is named"
  rm -rf "$WORK/site"
}

test_start "good_pages_pass"
page good "A good page"
page other "Another page"
assert_equals "pages: 2 pages are ready for readers and for search engines
status 0" "$(judged)" "nothing to say"
rm -rf "$WORK/site"

test_start "an_empty_site_is_no_success"
mkdir -p "$WORK/site"
assert_contains "status 1" "$(judged)" "no page was checked"

refused "a_long_title" "s|of the site|and very many more words that no search result would ever show|" "its title has"
refused "a_short_description" 's|content="Another page: [^"]*"|content="Short."|' "its description has 6 letters"
refused "two_h1" "s|<h2>Part</h2>|<h1>Part</h1>|" "it has 2 h1 headings"
refused "a_level_left_out" "s|<h2>Part</h2>|<h3>Part</h3>|" "an h3 follows an h1"
refused "another_canonical" "s|example.org/other/|example.org/good/|" "its canonical address is"
refused "no_author" "s|name=\"author\"|name=\"x\"|" "it names no author"
refused "data_that_cannot_be_read" 's|"TechArticle"}|"Tech"Article"}|' "structured data cannot be read"
refused "an_image_without_a_size" 's| width="1"||' "an image has no alt, width or height: a.svg"
refused "a_link_that_says_nothing" "s|The other page|here|" 'a link says only "here"'
refused "the_same_title" "s|Another page of|A good page of|" "the same title"

test_start "old_debt_may_only_shrink"
page OLD_PAGE "An old page" "s|One. Two. Three.|One. Two. Three. Four. Five. Six.|"
fresh="$(judged)"
judged --known "$WORK/known.json" --update >/dev/null
listed="$(judged --known "$WORK/known.json")"
page OLD_PAGE "An old page"
better="$(judged --known "$WORK/known.json")"
assert_contains "/OLD_PAGE/: it has an address with capitals or _: 1, not 0" "$fresh" "a new address in capitals"
assert_contains "paragraphs of more than five sentences: 1, not 0" "$fresh" "a new long paragraph"
assert_contains "status 0" "$listed" "known pages pass"
assert_contains "it is better than the list says" "$better" "the list has to follow"

test_start "a_description_is_what_the_page_says"
assert_equals "The pipeline is split in stages, so that a fault in the format is known within a minute." \
  "$(meta 'm.description("A", "**Status:** Accepted 2026-01-01", "Accepted\n\n2026-01-01\n\nIt needs:\n\n- a\n\nThe pipeline is split in stages, so that a fault in the format is known within a minute.\n", [], "x")')" \
  "neither the status nor a line that leads to a list"
assert_equals "Files are in a/*.lua and “b”/c" "$(meta 'm.plain("**Files** are in `a/*.lua` and \"b\"\\\\c")')" "code stays, quotes are safe"
assert_equals "True" "$(meta 'max(len(m.description("A", "word " * n, "", [], "x")) for n in range(1, 90)) <= 160')" "never too long"
assert_equals "True" "$(meta 'min(len(m.description("A" * n, "", "", [], "the .dotfiles manual")) for n in range(1, 90)) >= 70')" "never too short"

test_start "a_title_says_what_the_page_is_about"
assert_equals "Install — .dotfiles" "$(meta 'm.title("Install", " — .dotfiles")')" "with the site's name"
assert_equals "True" "$(meta 'max(len(m.title("ADR-011: " + "word " * n, " — .dotfiles")) for n in range(1, 60)) <= 65')" "never too long"
assert_contains "ADR-011: Keep" "$(meta 'm.title("ADR-011: Keep " + "word " * 20, " — .dotfiles")')" "more than its number"

test_start "structured_data_names_the_article_the_way_and_the_questions"
data="$(meta 'm.structured("https://e.org/a/", "Say \"a\"", "About", ("2026-01-01", "2026-02-02"), [("Home", "https://e.org/"), ("A", "https://e.org/a/")], m.questions("### Why?\n\nBecause.\n\n### How?\n\n- so\n"), "https://e.org/#author")')"
read_back="$(printf '%s' "$data" | sed 's/<[^>]*>//g' | python3 -c '
import json, sys
article, way, asked = json.load(sys.stdin)["@graph"]
print(article["@type"], article["dateModified"], [i["name"] for i in way["itemListElement"]], [q["name"] for q in asked["mainEntity"]])')"
assert_equals "TechArticle 2026-02-02 ['Home', 'A'] ['Why?']" "$read_back" "it can be read, and only answered questions are in it"

print_summary
