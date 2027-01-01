#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Edge and failure paths of tools/docs/build-manual-site.py, on synthetic
# manual trees and synthetic built sites (no ssg needed):
#   prepare  — a _toc.yml entry with no file, a page with no title, duplicate
#              headings, a link that resolves outside the repository, and a
#              tree that is not a git checkout;
#   finalize — pages without a prose block, headings that slug to nothing,
#              and every class of broken link it must refuse;
#   main     — bad invocations.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/build-manual-site.py"
WORK="$(mktemp -d -t manual-gen.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# new_manual <name> — a minimal repo/docs/manual tree (not a git checkout).
new_manual() {
  local root="$WORK/$1/repo/docs/manual"
  mkdir -p "$root/01-concepts"
  printf '# Home\n\nThe landing page.\n' >"$root/index.md"
  printf 'sections:\n  - group: "Concepts"\n    prefix: "01-concepts"\n    files:\n      - 01-a.md\n' >"$root/_toc.yml"
  printf '%s\n' "$root"
}

gen() { python3 "$GEN" "$@" 2>&1; }

# ── prepare ──────────────────────────────────────────────────────────────
test_start "manual_gen_missing_toc_file_fails"
m="$(new_manual missing)"
out="$(gen prepare "$m" "$WORK/missing/out" /manual/)"
rc=$?
assert_equals "1" "$rc" "a _toc.yml entry without a file fails the build"
test_start "manual_gen_missing_toc_file_named"
assert_contains "names missing files: 01-concepts/01-a.md" "$out" "the missing file is named"

test_start "manual_gen_untitled_page_fails"
m="$(new_manual untitled)"
printf 'No heading here.\n' >"$m/01-concepts/01-a.md"
out="$(gen prepare "$m" "$WORK/untitled/out" /manual/)"
rc=$?
assert_equals "1" "$rc" "a page without a '# ' title fails the build"
test_start "manual_gen_untitled_page_named"
assert_contains "01-concepts/01-a.md has no '# ' title" "$out" "the untitled page is named"

m="$(new_manual ok)"
cat >"$m/01-concepts/01-a.md" <<'MD'
# Chapter A

## Usage

[outside](../../../../../../../../elsewhere.md) and [repo file](../../../README.md)

A [link that
wraps](../../../LICENSE.md) here, and

```
[code
stays](../../../LICENSE.md)
```

## Usage

## Usage
MD
: >"$WORK/ok/repo/README.md"
out="$(gen prepare "$m" "$WORK/ok/out" /manual/)"
rc=$?
page="$WORK/ok/out/01-concepts/01-a.md"
test_start "manual_gen_prepare_succeeds_outside_git"
assert_equals "0" "$rc" "prepare works in a tree that is not a git checkout"
test_start "manual_gen_duplicate_headings_get_unique_ids"
assert_file_contains "$page" '#usage-3' "a third duplicate heading gets -3"
test_start "manual_gen_outside_link_left_alone"
assert_file_contains "$page" '(../../../../../../../../elsewhere.md)' "a link outside the repo is not rewritten"
test_start "manual_gen_repo_link_points_at_github"
assert_file_contains "$page" '/blob/main/README.md' "a repo file outside the manual links to GitHub"
test_start "manual_gen_link_that_wraps_is_a_link_too"
assert_file_contains "$page" 'wraps](https://github.com/sebastienrousseau/dotfiles/blob/main/LICENSE.md) here' "over two lines of a paragraph"
assert_file_contains "$page" 'stays](../../../LICENSE.md)' "but not in a code block"
test_start "manual_gen_date_falls_back_outside_git"
assert_file_contains "$page" "date: \"$(date +%Y-%m-%d)\"" "no git history falls back to today"

# field <page> <key>: one front matter value of a written page.
field() {
  python3 -c 'import json,sys
for line in open(sys.argv[1], encoding="utf-8"):
    key, _, value = line.partition(": ")
    if key == sys.argv[2]: print(json.loads(value)); break' "$@"
}

m="$(new_manual shape)"
o="$WORK/shape/out"
mkdir -p "$WORK/shape/repo/defaults" "$m/02-guides"
printf 'dotfiles_version = "9.8.7"\n' >"$WORK/shape/repo/defaults/.chezmoidata.toml"
cat >"$m/_toc.yml" <<'YML'
sections:
  - file: README.md
  - group: "Guides & more"
    prefix: "02-guides"
    files:
      - README.md
      - 01-long.md
YML
printf '# Overview\n\nWhat *this* `is`.\n\n## Part <one>\n\n## Part two\n' >"$m/README.md"
printf '# Guides\n\n- a list, not a lead\n' >"$m/02-guides/README.md"
printf '# Long\n\n%s\n' "$(printf 'word%.0s ' {1..60})" >"$m/02-guides/01-long.md"
out="$(gen prepare "$m" "$o" /manual/)"

test_start "manual_gen_each_page_lands_at_its_address"
assert_equals "manual: prepared 4 pages in $o" "$out" "the pages are counted"
assert_equals "./02-guides/01-long.md ./02-guides/index.md ./index.md ./overview.md" \
  "$(cd "$o" && find . -name '*.md' | sort | paste -sd' ' -)" "a section's README is its index, the root README is the overview"
test_start "manual_gen_titles_and_descriptions"
assert_equals "The .dotfiles Manual: concepts, tutorials, reference|Overview — .dotfiles Manual" "$(field "$o/index.md" title)|$(field "$o/overview.md" title)" "the landing page has the manual's title"
assert_equals "What this is. Covers Part, Part two. A page of the .dotfiles manual for macOS, Linux, WSL and PowerShell.|Guides. A page of the .dotfiles manual for macOS, Linux, WSL and PowerShell." \
  "$(field "$o/overview.md" description)|$(field "$o/02-guides/index.md" description)" "the lead describes the page, or what it covers does"
assert_equals "word word word word word word word word word word word word word word word word word word word word word word word word word word word word word word word…" \
  "$(field "$o/02-guides/01-long.md" description)" "a long lead is cut at a word"
test_start "manual_gen_eyebrow_and_crumb_name_the_group"
assert_equals "Manual · v9.8.7|Guides & more" "$(field "$o/overview.md" eyebrow)|$(field "$o/02-guides/01-long.md" eyebrow)" "the group, or the version"
assert_equals '|<li><a href="/manual/02-guides/">Guides &amp; more</a></li>' \
  "$(field "$o/overview.md" crumb_group)|$(field "$o/02-guides/01-long.md" crumb_group)" "the crumb links to the group's first page"
test_start "manual_gen_pager_follows_the_contents"
assert_equals "/manual/overview/|/manual/ /manual/02-guides/|/manual/02-guides/" \
  "$(for f in index overview 02-guides/01-long; do field "$o/$f.md" pager | grep -o 'href="[^"]*"' | cut -d'"' -f2 | paste -sd' ' -; done | paste -sd'|' -)" "previous and next, none past the ends"
test_start "manual_gen_contents_list_escapes_headings"
assert_contains '<ul><li><a href="#part">Part &lt;one&gt;</a></li><li><a href="#part-two">Part two</a></li></ul>' "$(field "$o/overview.md" toc)" "one entry per H2"

# ── finalize ─────────────────────────────────────────────────────────────
site="$WORK/site"
mkdir -p "$site/a" "$site/b" "$site/c"
cat >"$site/a/index.html" <<'HTML'
<html><body><h1 id="a">A</h1><div class="docs-body"><h2>!!!</h2><h2>Good</h2><h2>Upgrading to 0.2.581</h2><h3>Good</h3></div>
<div class="docs-meta"></div><nav class="pager"></nav><a href="https://example.com/x">ext</a><a href="#good">ok</a></body></html>
HTML
printf '<html><body><p>no prose block</p></body></html>\n' >"$site/b/index.html"
cat >"$site/c/index.html" <<'HTML'
<html><body><div class="docs-body"><h2>C</h2></div><div class="docs-meta"></div><nav class="pager"></nav>
<a href="#nowhere">x</a><a href="/manual/missing/">x</a><a href="/manual/a/#absent">x</a><a href="/manual/a/?q=1#good">x</a></body></html>
HTML
out="$(gen finalize "$site" /manual/)"
rc=$?
test_start "manual_gen_finalize_reports_problems"
assert_equals "1" "$rc" "broken links fail the build"
test_start "manual_gen_finalize_dangling_fragment"
assert_contains "c/index.html: dangling fragment #nowhere" "$out" "an in-page fragment with no target"
test_start "manual_gen_finalize_broken_link"
assert_contains "c/index.html: broken link /manual/missing/" "$out" "a link to a page that does not exist"
test_start "manual_gen_finalize_missing_remote_fragment"
assert_contains "c/index.html: /manual/a/#absent has no #absent" "$out" "a fragment missing on the target page"
test_start "manual_gen_finalize_query_link_resolves"
assert_output_not_contains "?q=1" printf '%s' "$out"
test_start "manual_gen_finalize_unsluggable_heading_kept"
assert_file_contains "$site/a/index.html" '<h2>!!!</h2>' "a heading with no slug is left without an id"
test_start "manual_gen_finalize_dots_vanish_as_on_github"
assert_file_contains "$site/a/index.html" '<h2 id="upgrading-to-02581">' "one link works on the site and on GitHub"
test_start "manual_gen_finalize_deeper_heading_deduplicated"
assert_file_contains "$site/a/index.html" '<h3 id="good-2">' "h3 ids avoid the h2 ids"
test_start "manual_gen_finalize_page_without_prose_untouched"
assert_equals "<html><body><p>no prose block</p></body></html>" "$(cat "$site/b/index.html")" "no prose block, no change"

site="$WORK/clean"
mkdir -p "$site/a"
printf 'x\n' | tee "$site/CNAME" "$site/highlight.css" "$site/highlight.0a1b.css" "$site/style.css" >/dev/null
cat >"$site/index.html" <<'HTML'
<html><head> <link rel="stylesheet" href="/highlight.0a1b.css" integrity="x"><link rel="stylesheet" href="/manual/style.css"></head>
<body><a href="#">top</a><a href="/manual/style.css#x">asset</a><a href="/manual/#">self</a><a href="/elsewhere/">other site</a><a href="/manual/a/#x&amp;y">amp</a></body></html>
HTML
printf '<p id="x&y">a</p>\n' >"$site/a/index.html"
out="$(gen finalize "$site" /manual/)"
rc=$?
test_start "manual_gen_finalize_accepts_resolving_links"
assert_equals "0:manual: 2 pages anchored; all internal links resolve" "$rc:$out" "an empty fragment, an asset and another site are no problem"
test_start "manual_gen_finalize_drops_what_ssg_adds"
assert_equals "a index.html style.css" "$(cd "$site" && find . -mindepth 1 -maxdepth 1 | sed 's|^./||' | sort | paste -sd' ' -)" "CNAME and the highlight sheets go"
assert_equals '<html><head><link rel="stylesheet" href="/manual/style.css"></head>' "$(head -1 "$site/index.html")" "with the sheet's link"

# ── main ─────────────────────────────────────────────────────────────────
test_start "manual_gen_usage_error"
gen bogus >/dev/null
assert_equals "64" "$?" "an unknown mode is a usage error"
test_start "manual_gen_usage_wrong_arity"
gen prepare only-one-arg >/dev/null
assert_equals "64" "$?" "a wrong argument count is a usage error"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
