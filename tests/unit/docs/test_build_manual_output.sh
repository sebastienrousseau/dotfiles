#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# What tools/docs/build-manual.sh writes, from a seven-page manual in a
# temporary repository: the script writes next to itself, so it never runs on
# this checkout. A stub pandoc wraps its input in a body, so no real one is
# needed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/manual-out.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
R="$WORK/repo"
mkdir -p "$R/tools" "$R/defaults" "$R/docs/manual/01-concepts" "$WORK/bin"
trace_copy "$REPO_ROOT/tools/docs" "$R/tools/docs"
# The copy counts as the scripts themselves when coverage is measured.
[[ -z "${COV_ROOT:-}" ]] || export COV_ROOT="$R"
printf 'dotfiles_version = "9.8.7"\n' >"$R/defaults/.chezmoidata.toml"
printf '# Welcome\n\nHello there.\n' >"$R/docs/manual/00-introduction.md"
printf '# Ideas\n\nFirst words.\n\n## Beta idea\n\nAbout beta.\n\n### Detail\n\nMore.\n\n## Alpha idea\n' \
  >"$R/docs/manual/01-concepts/01-ideas.md"
for chapter in 02-tutorials 03-reference 04-cookbook 05-appendices; do
  mkdir "$R/docs/manual/$chapter"
  printf '# Empty\n' >"$R/docs/manual/$chapter/01-empty.md"
done
printf '# Concept Index\n' >"$R/docs/manual/concept-index.md"
# The script dates each page from its last commit; only the introduction has
# one.
git init -q "$R"
git -C "$R" add docs/manual/00-introduction.md
GIT_AUTHOR_DATE="2020-02-03T10:00:00Z" git -C "$R" -c user.name=t -c user.email=t@example.invalid \
  -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m intro
cat >"$WORK/bin/pandoc" <<'STUB'
#!/usr/bin/env bash
in="$1" out="" after=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) out="$2" ;;
    --include-after-body=*) after="$(cat "${1#*=}")" ;;
  esac
  shift
done
printf '<html>\n<body>\n%s\n%s\n</body>\n</html>\n' "$(cat "$in")" "$after" >"$out"
STUB
chmod +x "${WORK:?}/bin/pandoc"
printf '#!/bin/sh\nexit 0\n' >"$WORK/bin/xelatex"
chmod +x "${WORK:?}/bin/xelatex"

LOG="$(PATH="$WORK/bin:$PATH" bash "$R/tools/docs/build-manual.sh" --clean --fast 2>&1)"
RC=$?
B="$R/_build/manual"

test_start "manual_build_writes_every_format"
assert_equals 0 "$RC" "the build succeeds"
for file in index.html style.css search.js search-index.json dotfiles.html dotfiles.html.gz \
  dotfiles.txt dotfiles.txt.gz dotfiles.epub dotfiles-md.tar.gz html.tar.gz SHA256SUMS \
  html/index.html html/style.css html/00-introduction.html html/01-concepts/01-ideas.html; do
  assert_file_exists "$B/$file" "$file"
done
assert_contains "skipping PDF (--fast mode)" "$LOG" "--fast leaves the PDF out"
assert_equals no "$([[ -e "$B/_master.md" ]] && echo yes || echo no)" "the assembled source is removed"

test_start "manual_page_carries_landmarks_and_its_way_back"
page="$(cat "$B/html/01-concepts/01-ideas.html")"
assert_contains '<a href="#main" class="skip-link">' "$page" "skip link"
assert_contains '<a href="../../index.html" class="brand-link">dotfiles<span class="version-badge">v9.8.7' "$page" "home, two folders up"
assert_contains '<li><a href="../index.html">Manual</a></li><li><a href="../../dotfiles.html">Single page</a></li>' "$page" "contents and single page"
assert_contains 'edit/main/docs/manual/01-concepts/01-ideas.md">Edit this page' "$page" "edit link"
assert_contains "Last updated: $(date +%Y)-" "$page" "a page git does not know gets the build date"
assert_contains "Last updated: 2020-02-03 ·" "$(cat "$B/html/00-introduction.html")" "another the date of its last commit"
assert_contains '<li><a href="./index.html">Home</a></li><li>' "$(cat "$B/dotfiles.html")" "the single page links home"

test_start "manual_contents_page_lists_every_page"
contents="$(cat "$B/html/index.html")"
assert_contains '  <li><a href="00-introduction.html">Welcome</a></li>' "$contents" "the introduction"
assert_contains '  <li><a href="01-concepts/01-ideas.html">Ideas</a></li>' "$contents" "a chapter"
assert_contains 'id="manual-search"' "$contents" "the search box"

test_start "manual_search_index_has_one_entry_per_section"
assert_equals "00-introduction.html|Welcome|Welcome|Hello there.
01-concepts/01-ideas.html|Ideas|Ideas|First words.
01-concepts/01-ideas.html|Ideas|Beta idea|About beta.
01-concepts/01-ideas.html|Ideas|Detail|More." \
  "$(python3 -c 'import json, sys
for e in json.load(open(sys.argv[1])):
    if e["file"] != "concept-index.html":
        print(e["file"], e["title"], e["section"], e["text"], sep="|")' "$B/search-index.json")" \
  "an empty section has none"

test_start "manual_search_finds_pages_from_either_search_box"
if command -v node >/dev/null 2>&1; then
  cat >"$WORK/search.mjs" <<'JS'
// Run search.js as the page at argv[3] would, search for "beta", and print
// the files the results link to.
import { existsSync, readFileSync } from 'node:fs';
const [, , root, page] = process.argv;
const base = 'https://example.invalid/';
const at = (url) => root + '/' + new URL(url, base + page).href.slice(base.length);
let type;
const box = { value: 'beta', addEventListener: (_, run) => { type = run; } };
const list = { innerHTML: '' };
globalThis.document = {
  currentScript: { src: base + 'search.js' },
  getElementById: (id) => (id === 'manual-search' ? box : list),
};
globalThis.fetch = async (url) => ({ json: async () => JSON.parse(readFileSync(at(url), 'utf8')) });
(0, eval)(readFileSync(root + '/search.js', 'utf8'));
setTimeout(() => type(), 50);
setTimeout(() => {
  const links = [...list.innerHTML.matchAll(/href="([^"]+)"/g)].map((m) => at(m[1]));
  console.log([...new Set(links)].map((f) => f.slice(root.length + 1) + ' ' + existsSync(f)).sort().join('\n'));
}, 400);
JS
  for page in index.html html/index.html; do
    assert_equals "html/01-concepts/01-ideas.html true
html/concept-index.html true" "$(node "$WORK/search.mjs" "$B" "$page" 2>&1)" "$page"
  done
else
  test_skip "node is not installed"
fi

test_start "manual_landing_page_shows_the_formats_that_exist"
landing="$(cat "$B/index.html")"
assert_contains "<title>The .dotfiles Manual — v9.8.7</title>" "$landing" "the version"
assert_contains 'dotfiles.txt">ASCII text</a> <span class="size">'"$(wc -c <"$B/dotfiles.txt" | tr -d ' ')B</span>" "$landing" "a size"
# shellcheck disable=SC2016 # the page shows the variable's name
assert_contains 'bash "$installer_dir/dotfiles-install.sh"' "$landing" "the quick start keeps its variable"
assert_not_contains "dotfiles.pdf" "$landing" "no PDF, no link"
assert_equals "</html>" "$(tail -1 "$B/index.html")" "the page is complete"
printf 'pdf' >"$B/dotfiles.pdf"
PATH="$WORK/bin:$PATH" bash "$R/tools/docs/build-manual.sh" --fast >/dev/null 2>&1
assert_contains '<li><a href="dotfiles.pdf">PDF</a> <span class="size">3B</span></li>' "$(cat "$B/index.html")" "with a PDF, its link"

print_summary
