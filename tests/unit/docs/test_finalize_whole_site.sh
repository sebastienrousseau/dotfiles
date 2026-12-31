#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tools/docs/finalize-site.py on a small built site, from the start: the icon,
# the site map and the headings are there after it, and a dead link, or a script
# that is not the one it was, fails.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! PYTHON="$(python3 -c 'import sys; print(sys.executable)' 2>/dev/null)"; then
  test_start "finalize_whole_site"
  test_skip "python3 is not installed"
  print_summary
  exit 0
fi
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/finalize_whole_site.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
S="$WORK/site"
# page ADDRESS TITLE HEAD BODY: one page that has all a page needs.
page() {
  printf '<html><head><title>%s</title><meta name="description" content="%s: a description long enough to say what somebody finds on this page."><meta name="author" content="A. Writer"><link rel="canonical" href="https://doc.example/%s">%s</head><body><h1>%s</h1><div class="docs-body">%s</div><div class="docs-meta"></div><nav class="pager"></nav></body></html>' \
    "$2" "$2" "$1" "$3" "$2" "$4" >"$S/$1index.html"
}
# site HEAD BODY: a new site of two pages; finish: sets OUT and RC.
site() {
  rm -rf "${S:?}"
  mkdir -p "$S/guide"
  page "" "The first page" "$1" "$2"
  page guide/ "The whole guide" "" '<h2>First step</h2>'
  : >"$S/guide/robots.txt"
}
finish() {
  RC=0
  OUT="$("$PYTHON" -B "$REPO_ROOT/tools/docs/finalize-site.py" "$S" https://doc.example 2>&1)" || RC=$?
}

test_start "a_site_is_finished_for_its_readers"
site "" '<a href="/guide/#first-step">start</a>'
finish
assert_equals "0" "$RC" "it passes: $OUT"
assert_contains "site: sitemap.xml lists 2 canonical pages; favicon.ico at the root" "$OUT" "and says what it did"
assert_equals "2" "$(grep -c '<loc>https://doc.example/' "$S/sitemap.xml")" "each page is on the map"
assert_true 'cmp -s "$S/favicon.ico" "$REPO_ROOT/docs/site/layouts/favicon.ico"' "the icon is ours"
assert_contains 'id="first-step"' "$(cat "$S/guide/index.html")" "a heading can be linked to"
assert_file_not_exists "$S/guide/robots.txt" "and only the root speaks to robots"

test_start "a_page_that_misses_something_is_not_published"
site "" ""
sed 's/<title>[^<]*/<title>/' "$S/guide/index.html" >"$WORK/untitled"
mv "$WORK/untitled" "$S/guide/index.html"
finish
assert_equals "1" "$RC" "it fails"
assert_contains "/guide/: its title has 0 letters" "$OUT" "and names the page and the fault"

test_start "a_dead_link_fails_before_anything_is_published"
site "" '<a href="/guide/#no-such-step">start</a>'
finish
assert_equals "1" "$RC" "it fails"
assert_contains "no-such-step" "$OUT" "with the link"
assert_file_not_exists "$S/sitemap.xml" "and writes no map"

test_start "a_page_or_script_that_is_not_there_fails"
site '<link rel="alternate" hreflang="fr" href="https://doc.example/fr/"><link rel="alternate" hreflang="de"><script src="/app.js" integrity="sha384-AAAA"></script>' ""
echo 'other()' >"$S/app.js"
finish
assert_equals "1" "$RC" "it fails"
assert_contains "site: index.html: hreflang alternate https://doc.example/fr/ is not a page in the build" "$OUT" "the other language"
assert_contains 'site: index.html: hreflang alternate <link rel="alternate" hreflang="de"> is not a page' "$OUT" "one without an address"
assert_contains "site: index.html: integrity hash does not match /app.js" "$OUT" "and the script"

print_summary
