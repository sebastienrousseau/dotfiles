#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# tools/docs/build-manual.sh on a small manual of its own: every format it
# writes, the pages, the search index and the checksums, and that a warning
# from pandoc fails the build.
#
# The builder takes the tree it is in as the repository and writes there, so
# the tree is a fixture that links to tools/docs, and the builder runs by its
# path from it (coverage traces resolve that path against the repository).
# pandoc is a stub that keeps pandoc's contract: with --fail-if-warnings a
# warning is exit 3.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/build-manual.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "$WORK"' EXIT
TREE="$WORK/tree" STUBS="$WORK/stubs"
OUT="$TREE/_build/manual"
MANUAL="$TREE/docs/manual"
mkdir -p "$TREE/tools" "$TREE/defaults" "$MANUAL/01-concepts" "$MANUAL/02-tutorials" "$MANUAL/03-reference" \
  "$MANUAL/04-cookbook" "$MANUAL/05-appendices" "$STUBS"
ln -s "$REPO_ROOT/tools/docs" "$TREE/tools/docs"
printf 'dotfiles_version = "9.8.7"\n' >"$TREE/defaults/.chezmoidata.toml"

printf '# Introduction\n\nStart with [trust](01-concepts/02-trust.md).\n\n## Why this\n\nBecause it is signed.\n' \
  >"$MANUAL/00-introduction.md"
printf '# Trust\n\n## Signed releases\n\nEvery release.\n\n### Keys\n\nOne key. See [the start](../01-concepts/02-trust.md#keys).\n' \
  >"$MANUAL/01-concepts/02-trust.md"
printf -- '---\nrender_with_liquid: false\n---\n\n# First `install` & <run>\n\n## A clean machine\n\nRun it.\n' >"$MANUAL/02-tutorials/01-first.md"
printf '# Command Index\n\nwritten by its own generator\n' >"$MANUAL/command-index.md"
for page in 03-reference/01-cli 04-cookbook/01-recipes 05-appendices/A-licence; do
  echo "# Page $page" >"$MANUAL/$page.md"
done
# A page larger than a megabyte, for the sizes.
{
  printf '# Big\n\n'
  awk 'BEGIN { for (i = 0; i < 17000; i++) print "0123456789012345678901234567890123456789012345678901234567890123" }'
} >"$MANUAL/02-tutorials/02-big.md"

# The builder asks git when a page last changed.
git -C "$TREE" init -q
git -C "$TREE" add docs/manual/00-introduction.md
GIT_AUTHOR_DATE="2024-02-03T04:05:06Z" git -C "$TREE" -c user.email=t@example.com -c user.name=t -c commit.gpgsign=false \
  commit -qm intro

cat >"$STUBS/pandoc" <<'EOF'
#!/usr/bin/env bash
strict=0 to="" out="" src="" after=""
printf '%s\n' "$*" >>"$PANDOC_LOG"
while (($#)); do
  case "$1" in
    --fail-if-warnings) strict=1 ;;
    --include-after-body=*) after="$(cat "${1#*=}")" ;;
    -t) to="$2" ;;
    -o) out="$2" ;;
    *.md) src="$1" ;;
  esac
  shift
done
if [[ "$to" == "${WARN_ON:-none}" ]]; then
  echo "[WARNING] Missing character: There is no ✓ in font" >&2
  ((strict)) && exit 3
fi
if [[ "$to" == html5 ]]; then
  printf '<html>\n<body>\n%s\n%s\n</body>\n</html>\n' "$(cat "$src")" "$after" >"$out"
else
  { echo "format $to"; cat "$src"; } >"$out"
fi
EOF
printf '#!/bin/sh\nexit 0\n' | tee "$STUBS/tectonic" >"$STUBS/xelatex"
chmod +x "$STUBS/pandoc" "$STUBS/xelatex" "$STUBS/tectonic"
SYS="$(path_without "$WORK/sys" pandoc xelatex tectonic)"

# build [VAR=value...] -- ARGS...: sets B_RC and B_OUT.
build() {
  local -a vars=()
  while [[ "$1" != -- ]]; do
    vars+=("$1")
    shift
  done
  shift
  B_RC=0
  : >"$WORK/pandoc.log"
  B_OUT="$(cd "$TREE" && env PATH="$STUBS:$SYS" PANDOC_LOG="$WORK/pandoc.log" ${vars[@]+"${vars[@]}"} \
    bash tools/docs/build-manual.sh "$@" 2>&1)" || B_RC=$?
}

test_start "help_lists_the_formats_and_builds_nothing"
build -- --help
assert_equals "0" "$B_RC" "--help exits 0"
assert_not_contains "Prerequisites" "$B_OUT" "and prints its header only"
assert_contains "Usage:" "$B_OUT" "with the usage"
assert_contains "--fast" "$B_OUT" "and the options"
assert_dir_not_exists "$OUT" "nothing is built"

test_start "a_full_build_writes_every_format"
build --
assert_equals "0" "$B_RC" "a build without warnings succeeds ($(tail -1 <<<"$B_OUT"))"
assert_contains "found 8 manual files" "$B_OUT" "it finds the pages"
for f in dotfiles.html dotfiles.html.gz html.tar.gz dotfiles.epub dotfiles.pdf dotfiles.txt dotfiles.txt.gz \
  dotfiles-md.tar.gz search-index.json search.js style.css index.html html/index.html html/style.css SHA256SUMS; do
  assert_true '[[ -s "$OUT/$f" ]]' "$f is there"
done
assert_file_not_exists "$OUT/_master.md" "the assembled source is removed"
assert_equals "9" "$(wc -l <"$OUT/SHA256SUMS" | tr -d ' ')" "nine files have a checksum"
assert_contains "--pdf-engine=tectonic" "$(cat "$WORK/pandoc.log")" "tectonic makes the PDF when it is there"

test_start "the_single_page_has_every_chapter_in_order"
page="$(cat "$OUT/dotfiles.html")"
assert_equals "# Introduction
# Trust
# First \`install\` & <run>
# Big
# Page 03-reference/01-cli
# Page 04-cookbook/01-recipes
# Page 05-appendices/A-licence
# Command Index" "$(grep '^# ' "$OUT/dotfiles.html")" "introduction, chapters, index"
assert_contains 'version: 9.8.7' "$page" "with the version"
assert_contains 'Skip to main content' "$page" "and a link past the navigation"
assert_contains '<main id="main" role="main">' "$page" "to the text"
assert_file_not_exists "$OUT/dotfiles.html.bak" "no backup is left"

test_start "the_contents_names_each_chapter"
index="$(cat "$OUT/html/index.html")"
assert_contains '<a href="01-concepts/02-trust.html">Trust</a>' "$index" "by its first heading"
assert_contains '<a href="02-tutorials/01-first.html">First <code>install</code> &amp; &lt;run></a>' "$index" "also after front matter, as HTML"

test_start "the_licence_is_the_one_the_repository_has"
for f in index.html html/index.html; do
  page="$(cat "$OUT/$f")"
  # Each licence file linked must be in the repository.
  links="$(grep -o 'blob/main/LICENSE[A-Z-]*' "$OUT/$f" | sort -u | sed 's|blob/main/||')"
  assert_equals "LICENSE-APACHE LICENSE-MIT" "$(echo $links)" "$f links to both licences"
  for l in $links; do assert_file_exists "$REPO_ROOT/$l" "$l is a file"; done
  assert_not_contains "MIT License" "$page" "$f does not name one alone"
done
assert_contains "rights: Apache-2.0 OR MIT" "$(cat "$OUT/dotfiles.html")" "the metadata has the SPDX expression"
assert_contains "--metadata rights=Apache-2.0 OR MIT" "$(cat "$WORK/pandoc.log")" "and so has the EPUB"

test_start "each_page_links_back"
sub="$(cat "$OUT/html/01-concepts/02-trust.html")"
assert_contains '<a href="../../index.html" class="brand-link">' "$sub" "a page in a chapter goes up two levels"
assert_contains 'https://github.com/sebastienrousseau/dotfiles/edit/main/docs/manual/01-concepts/02-trust.md' "$sub" "and to its source"
assert_contains "Last updated: $(date +%Y)-" "$sub" "a page not yet committed is dated today"
top="$(cat "$OUT/html/00-introduction.html")"
assert_contains '<a href="../index.html" class="brand-link">' "$top" "one at the top goes up one"
assert_contains "Last updated: 2024-02-03" "$top" "a committed page has the date of its commit"
assert_contains '<li><a href="01-concepts/02-trust.html">' "$(cat "$OUT/html/index.html")" "and the contents lists it"

test_start "the_indexes"
assert_equals "- A clean machine
- Signed releases" "$(grep '^- ' "$MANUAL/concept-index.md")" "the concept index has the headings of the chapters"
assert_contains "render_with_liquid: false" "$(cat "$MANUAL/concept-index.md")" "and keeps Jekyll off them"
assert_file_contains "$MANUAL/command-index.md" "written by its own generator" "the command index is left alone"
assert_equals 'Keys|One key. See [the start](../01-concepts/02-trust.md#keys).|01-concepts/02-trust.html' \
  "$(jq -r '.[] | select(.section == "Keys") | "\(.section)|\(.text)|\(.file)"' "$OUT/search-index.json")" \
  "search finds a section, its text and its page"

test_start "the_landing_page"
landing="$(cat "$OUT/index.html")"
assert_contains 'The .dotfiles Manual — v9.8.7' "$landing" "names the version"
assert_contains '<a href="dotfiles.pdf">PDF</a>' "$landing" "links the PDF"
assert_true 'grep -Eq "dotfiles.html\">HTML single page</a> <span class=\"size\">[0-9]+M<" "$OUT/index.html"' "sizes in megabytes"
assert_true 'grep -Eq "dotfiles.html.gz\">.*<span class=\"size\">[0-9]+K<" "$OUT/index.html"' "or kilobytes"

test_start "clean_removes_what_was_there"
echo old >"$OUT/stale.txt"
build -- --fast
assert_file_exists "$OUT/stale.txt" "a build keeps the directory"
build -- --fast --clean
assert_equals "0" "$B_RC" "--clean succeeds"
assert_file_not_exists "$OUT/stale.txt" "and starts from an empty one"

test_start "fast_and_missing_latex_leave_out_the_pdf"
assert_contains "WARN: skipping PDF (--fast mode)" "$B_OUT" "--fast says so"
assert_file_not_exists "$OUT/dotfiles.pdf" "no PDF"
assert_not_contains "dotfiles.pdf" "$(cat "$OUT/index.html")" "nor a link to one"
assert_equals "8" "$(wc -l <"$OUT/SHA256SUMS" | tr -d ' ')" "nor a checksum"
mkdir -p "$WORK/nolatex"
cp "$STUBS/pandoc" "$WORK/nolatex/pandoc"
build PATH="$WORK/nolatex:$SYS" -- --clean
assert_equals "0" "$B_RC" "without LaTeX the rest is built"
assert_contains "WARN: skipping PDF (xelatex/tectonic not available)" "$B_OUT" "and the log says why there is no PDF"

test_start "xelatex_makes_the_pdf_without_tectonic"
cp "$STUBS/xelatex" "$WORK/nolatex/xelatex"
build PATH="$WORK/nolatex:$SYS" -- --clean
assert_contains "--pdf-engine=xelatex" "$(cat "$WORK/pandoc.log")" "it is the engine"

test_start "pandoc_is_required"
build PATH="$SYS" -- --clean
assert_equals "1" "$B_RC" "without it the build stops"
assert_contains "ERROR: pandoc is required" "$B_OUT" "and says what to install"
assert_file_exists "$OUT/dotfiles.pdf" "before --clean removed the last build"

for format in html5 pdf epub3 plain; do
  test_start "build_manual_denies_warnings_$format"
  build WARN_ON="$format" -- --clean
  assert_equals "3" "$B_RC" "a warning in $format fails the build"
  assert_contains "Missing character" "$B_OUT" "and is shown"
done

test_start "a_tree_without_history_builds"
mv "$TREE/.git" "$WORK/history"
build GIT_CEILING_DIRECTORIES="$WORK" -- --fast
assert_equals "0" "$B_RC" "a release tarball builds"
assert_contains "Last updated: $(date +%Y)-" "$(cat "$OUT/html/00-introduction.html" 2>/dev/null)" "its pages have the build date"
mv "$WORK/history" "$TREE/.git"

test_start "a_list_of_pages_that_breaks_off_builds_nothing"
mkdir -p "${WORK:?}/half"
printf '#!/bin/sh\n[ -z "${IN_STUB:-}" ] || exit 99\nexport IN_STUB=1\n"%s" "$@" | head -n 1\nexit 2\n' "$(type -P find)" >"${WORK:?}/half/find"
chmod +x "${WORK:?}/half/find"
build PATH="$WORK/half:$STUBS:$SYS" -- --fast
assert_not_equals "0" "$B_RC" "a book without some of its pages is not a book"
assert_contains "could not all be listed" "$B_OUT" "and the reason is named"

test_start "a_failed_checksum_leaves_no_manifest"
printf '#!/bin/sh\nexit 1\n' | tee "$STUBS/sha256sum" >"$STUBS/shasum"
chmod +x "$STUBS/sha256sum" "$STUBS/shasum"
build -- --clean
assert_equals "1" "$B_RC" "the build fails"
assert_contains "ERROR: manual asset checksum generation failed" "$B_OUT" "and says where"
assert_equals "" "$(find "$OUT" -name "SHA256SUMS*")" "no partial SHA256SUMS is left"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
