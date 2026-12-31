#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# build-manual.sh — Generate dotfiles documentation in 9 formats.
#
# Produces from docs/manual/ Markdown sources:
#   HTML (single page)              with search, skip-links, ARIA
#   HTML (multi-page tree)          with edit-this-page + last-modified
#   HTML gzipped (single)
#   HTML gzipped (tar.gz, multi-page)
#   EPUB 3
#   PDF (if xelatex available)      with cover page and metadata
#   ASCII text
#   ASCII gzipped
#   Markdown source (tar.gz)
#   SHA256SUMS
#   Landing page                    with FAQ JSON-LD, Open Graph, search
#   search-index.json               client-side search index
#
# Usage:
#   bash tools/docs/build-manual.sh           # full build
#   bash tools/docs/build-manual.sh --fast    # skip PDF
#   bash tools/docs/build-manual.sh --clean   # remove _build/manual first
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SOURCE_DIR="$REPO_ROOT/docs/manual"
PARTS_DIR="$REPO_ROOT/tools/docs/manual"
BUILD_DIR="$REPO_ROOT/_build/manual"
HTML_DIR="$BUILD_DIR/html"
VERSION="$(awk -F'"' '/^dotfiles_version/ {print $2; exit}' "$REPO_ROOT/defaults/.chezmoidata.toml")"
TITLE=".dotfiles Manual"
SUBTITLE="A Trusted Agent Workstation for macOS, Linux, and WSL"
REPO_URL="https://github.com/sebastienrousseau/dotfiles"
RIGHTS="Apache-2.0 OR MIT"
BUILD_DATE="$(date +%Y-%m-%d)"

FAST=false
CLEAN=false
parse_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      --fast) FAST=true ;;
      --clean) CLEAN=true ;;
      --help | -h)
        sed -n '/^#/!q; s/^# //; s/^#//; p' "$0"
        exit 0
        ;;
    esac
  done
}
parse_args "$@"

# -----------------------------------------------------------------------------
# Utilities
# -----------------------------------------------------------------------------

log() { printf '[manual] %s\n' "$*"; }
warn() { printf '[manual] WARN: %s\n' "$*" >&2; }
die() {
  printf '[manual] ERROR: %s\n' "$*" >&2
  exit 1
}

have() { command -v "$1" >/dev/null 2>&1; }

human_size() {
  local bytes="$1"
  if [[ $bytes -lt 1024 ]]; then
    echo "${bytes}B"
  elif [[ $bytes -lt 1048576 ]]; then
    echo "$((bytes / 1024))K"
  else
    echo "$((bytes / 1048576))M"
  fi
}

file_size() {
  [[ -f "$1" ]] || return 1
  stat -f%z "$1" 2>/dev/null || stat -c%s "$1" 2>/dev/null
}

# size_of <file>: the size of a built file for people, or nothing.
size_of() {
  [[ -f "$BUILD_DIR/$1" ]] || return 0
  human_size "$(file_size "$BUILD_DIR/$1")"
}

# shellcheck source=manual/landing.sh
source "$PARTS_DIR/landing.sh"

# -----------------------------------------------------------------------------
# Prerequisites
# -----------------------------------------------------------------------------

have pandoc || die "pandoc is required. Install via: brew install pandoc (or apt/dnf)"
have gzip || die "gzip is required"
have tar || die "tar is required"

PDF_SUPPORT=false
if have xelatex || have tectonic; then
  PDF_SUPPORT=true
fi

# -----------------------------------------------------------------------------
# Clean
# -----------------------------------------------------------------------------

if $CLEAN; then
  log "cleaning $BUILD_DIR"
  rm -rf "$BUILD_DIR"
fi
mkdir -p "$BUILD_DIR" "$HTML_DIR"

# -----------------------------------------------------------------------------
# File discovery
# -----------------------------------------------------------------------------

collect_files() {
  local files=() found f
  [[ -f "$SOURCE_DIR/00-introduction.md" ]] && files+=("$SOURCE_DIR/00-introduction.md")
  for dir in 01-concepts 02-tutorials 03-reference 04-cookbook 05-appendices; do
    if [[ -d "$SOURCE_DIR/$dir" ]]; then
      # A list that breaks off would leave pages out of the book.
      found="$(find "$SOURCE_DIR/$dir" -maxdepth 1 -name '*.md' -type f | sort)" || return 1
      while IFS= read -r f; do [[ -z "$f" ]] || files+=("$f"); done <<<"$found"
    fi
  done
  [[ -f "$SOURCE_DIR/concept-index.md" ]] && files+=("$SOURCE_DIR/concept-index.md")
  [[ -f "$SOURCE_DIR/command-index.md" ]] && files+=("$SOURCE_DIR/command-index.md")
  printf '%s\n' "${files[@]}"
}

FILES_LIST="$(collect_files)" || die "the pages under $SOURCE_DIR could not all be listed"
TOTAL_FILES=$(echo "$FILES_LIST" | wc -l | tr -d ' ')
log "found $TOTAL_FILES manual files"

# -----------------------------------------------------------------------------
# Auto-generate concept + command indexes
# -----------------------------------------------------------------------------

build_indexes() {
  log "generating concept-index"
  {
    # `render_with_liquid: false` is required, not decoration. Jekyll otherwise
    # parses `{{ ... }}` and `{% ... %}` inside the page, and concept headings
    # come from manual prose that contains both. Every other doc under docs/
    # carries it; omitting it here made every run of this script strip it back
    # off, so the checked-in file and the generator disagreed permanently.
    echo "---"
    echo "render_with_liquid: false"
    echo "---"
    echo ""
    echo "# Concept Index"
    echo ""
    echo "Alphabetical list of concepts covered in the manual."
    echo ""
    grep -rhE '^## [A-Z]' "$SOURCE_DIR"/{01-concepts,02-tutorials,03-reference,04-cookbook,05-appendices}/*.md 2>/dev/null |
      sed 's/^## //' |
      sort -u |
      awk '{ print "- " $0 }'
  } >"$SOURCE_DIR/concept-index.md.gen"
  mv "$SOURCE_DIR/concept-index.md.gen" "$SOURCE_DIR/concept-index.md"

  # command-index.md is deliberately NOT generated here.
  #
  # tools/docs/generate-command-index.sh owns that file, and the CI job
  # `Generators / command-index` checks its output. This function used to write
  # it too, from a different source (backticked `dot ...` strings scraped out of
  # the manual) in a different format (a bullet list, no frontmatter, no
  # descriptions). The two disagreed completely, so whichever ran last won:
  # running build-manual.sh alone replaced the table with a bullet list and
  # dropped the frontmatter, which fails that CI job for reasons unrelated to
  # whatever the author was actually doing.
  #
  # One generator per generated file. This one reads command-index.md when it
  # assembles the manual; it does not write it.
}

build_indexes

# -----------------------------------------------------------------------------
# Assemble master Markdown
# -----------------------------------------------------------------------------

MASTER_MD="$BUILD_DIR/_master.md"

# master_header: the metadata block pandoc reads.
master_header() {
  echo "---"
  echo "title: $TITLE"
  echo "subtitle: $SUBTITLE"
  echo "version: $VERSION"
  echo "date: $BUILD_DATE"
  echo "lang: en"
  echo "author: Sebastien Rousseau"
  echo "publisher: EUXIS"
  echo "rights: $RIGHTS"
  echo "---"
  echo ""
}

# master_chapters: every manual file, links between them made internal.
master_chapters() {
  echo "$FILES_LIST" | while IFS= read -r f; do
    [[ -f "$f" ]] || continue
    sed -E '
      s|\[([^]]+)\]\(\.\./?([0-9]+-[a-z]+/[0-9A-Z]+-[a-z-]+)\.md(#[a-z0-9-]+)?\)|[\1](\3)|g
      s|\[([^]]+)\]\(([0-9A-Z]+-[a-z-]+)\.md(#[a-z0-9-]+)?\)|[\1](\3)|g
    ' "$f"
    echo ""
    echo ""
  done
}

{
  master_header
  master_chapters
} >"$MASTER_MD"

MASTER_SIZE=$(wc -c <"$MASTER_MD")
log "master markdown: $(human_size "$MASTER_SIZE")"

# -----------------------------------------------------------------------------
# Enhanced CSS with accessibility + search
# -----------------------------------------------------------------------------

write_css() {
  # Apple-inspired design system, mirroring dotfiles.io
  # (VitePress + custom Apple-style theme). Token names align with
  # the public site so an upstream redesign here travels there too.
  cat "$PARTS_DIR/style.css" "$PARTS_DIR/colours.css" >"$BUILD_DIR/style.css"
}

# -----------------------------------------------------------------------------
# Client-side search index + script
# -----------------------------------------------------------------------------

build_search_index() {
  log "building search index"
  local idx="$BUILD_DIR/search-index.json"

  python3 "$PARTS_DIR/search-index.py" "$SOURCE_DIR" >"$idx"

  local sz
  sz=$(file_size "$idx")
  log "  → search-index.json ($(human_size "$sz"), $(python3 -c "import json; print(len(json.load(open('$idx'))))") entries)"

  # Search widget JS
  cat >"$BUILD_DIR/search.js" <<'JSEOF'
(function() {
  const input = document.getElementById('manual-search');
  const results = document.getElementById('manual-search-results');
  if (!input || !results) return;

  let index = [];
  // Both the landing page and html/index.html load this file: find the index
  // and the pages from where the script is, not from the page.
  const script = document.currentScript.src;
  fetch(new URL('search-index.json', script)).then(r => r.json()).then(data => { index = data; });

  let debounce;
  input.addEventListener('input', () => {
    clearTimeout(debounce);
    debounce = setTimeout(() => {
      const q = input.value.trim().toLowerCase();
      if (q.length < 2) { results.innerHTML = ''; return; }
      const terms = q.split(/\s+/);
      const hits = index.filter(e => {
        const haystack = (e.title + ' ' + e.section + ' ' + e.text).toLowerCase();
        return terms.every(t => haystack.includes(t));
      }).slice(0, 10);
      results.innerHTML = hits.length
        ? '<ul class="search-results">' + hits.map(h =>
            `<li><a href="${new URL('html/' + h.file, script)}"><strong>${h.title}</strong> <span class="hit-section">— ${h.section}</span></a></li>`
          ).join('') + '</ul>'
        : '<p class="search-results">No results.</p>';
    }, 150);
  });
})();
JSEOF
  log "  → search.js"
}

# -----------------------------------------------------------------------------
# HTML single page
# -----------------------------------------------------------------------------

# site_nav <home> <links>: the top bar, its links before the GitHub one.
site_nav() {
  printf '%s' "<nav class=\"site-nav\" aria-label=\"Site\"><div class=\"site-nav-inner\"><a href=\"$1\" class=\"brand-link\">dotfiles<span class=\"version-badge\">v$VERSION</span></a><ul class=\"site-nav-links\">$2<li><a href=\"$REPO_URL\">GitHub</a></li></ul></div></nav>"
}

# inject_landmarks <file> <nav>: skip link, top bar and ARIA landmarks around
# the body pandoc wrote (matches dotfiles.io UX).
inject_landmarks() {
  sed -i.bak "
    s|<body>|<body>\\
<a href=\"#main\" class=\"skip-link\">Skip to main content</a>\\
$2\\
<main id=\"main\" role=\"main\">|
    s|</body>|</main>\\
</body>|
  " "$1" && rm -f "$1.bak"
}

build_html_single() {
  local out="$BUILD_DIR/dotfiles.html"
  log "building HTML single page"
  write_css
  pandoc --fail-if-warnings "$MASTER_MD" \
    -f markdown \
    -t html5 \
    --standalone \
    --toc \
    --toc-depth=3 \
    --section-divs \
    --metadata lang=en \
    --metadata title="$TITLE" \
    --metadata subtitle="$SUBTITLE — v$VERSION" \
    --css=style.css \
    -o "$out"

  inject_landmarks "$out" "$(site_nav ./index.html "<li><a href=\"./index.html\">Home</a></li>")"

  local sz
  sz=$(file_size "$out")
  log "  → dotfiles.html ($(human_size "$sz"))"
}

# -----------------------------------------------------------------------------
# HTML multi-page (one HTML per source file) with edit links + last-modified
# -----------------------------------------------------------------------------

# page_footer <last-modified> <source>: edit link and date for one page.
page_footer() {
  cat <<FOOT
<div class="page-footer">
  <p>Last updated: $1 · <a href="$REPO_URL/edit/main/docs/manual/$2">Edit this page on GitHub</a></p>
  <p><a href="../index.html">← Manual home</a></p>
</div>
FOOT
}

# page_nav <source>: the top bar of one page. `up` = path back to BUILD_DIR
# (landing root). For html/foo.html, that's `../`. For html/a/b.html it's
# `../../` (one ../ per slash in the source path). Without its first ../ it is
# the path back to html/.
page_nav() {
  local slashes="${1//[^\/]/}" up="../"
  up+="${slashes//\//../}"
  site_nav "${up}index.html" "<li><a href=\"${up#../}index.html\">Manual</a></li><li><a href=\"${up}dotfiles.html\">Single page</a></li>"
}

# build_page <file>: one HTML page from one Markdown file.
build_page() {
  local rel_src="${1#"$SOURCE_DIR"/}"
  local outpath="$HTML_DIR/${rel_src%.md}.html"
  local last_modified
  mkdir -p "$(dirname "$outpath")"
  # A release tarball has no history: the build date stands in.
  last_modified="$(git -C "$REPO_ROOT" log -1 --format='%ai' -- "docs/manual/$rel_src" 2>/dev/null | cut -d' ' -f1)" || true

  pandoc --fail-if-warnings "$1" \
    -f markdown \
    -t html5 \
    --standalone \
    --toc \
    --toc-depth=3 \
    --metadata lang=en \
    --metadata title="$(basename "$1" .md)" \
    --css=../style.css \
    --include-after-body=<(page_footer "${last_modified:-$BUILD_DATE}" "$rel_src") \
    -o "$outpath"
  inject_landmarks "$outpath" "$(page_nav "$rel_src")"
}

# index_header: the head, top bar and title of the table of contents page.
index_header() {
  echo '<!DOCTYPE html>'
  echo '<html lang="en">'
  echo '<head><meta charset="UTF-8">'
  echo '<meta name="viewport" content="width=device-width, initial-scale=1">'
  echo "<title>$TITLE — v$VERSION</title>"
  echo '<link rel="stylesheet" href="style.css">'
  echo '</head>'
  echo '<body>'
  echo '<a href="#main" class="skip-link">Skip to main content</a>'
  echo '<nav class="site-nav" aria-label="Site"><div class="site-nav-inner">'
  echo "<a href=\"../index.html\" class=\"brand-link\">dotfiles<span class=\"version-badge\">v$VERSION</span></a>"
  echo '<ul class="site-nav-links">'
  echo '<li><a href="./index.html">Manual</a></li>'
  echo '<li><a href="../dotfiles.html">Single page</a></li>'
  echo "<li><a href=\"$REPO_URL\">GitHub</a></li>"
  echo '</ul></div></nav>'
  echo '<main id="main" role="main">'
  echo '<section class="hero" style="padding:3rem 1rem 2rem;border-bottom:0;margin-bottom:1rem;">'
  echo "<h1>$TITLE</h1>"
  echo "<p class=\"tagline\">$SUBTITLE</p>"
  echo '</section>'
}

# page_title <file>: its first heading as HTML; the front matter comes before it.
page_title() {
  sed -n '/^# /{s/^# *//;s/&/\&amp;/g;s/</\&lt;/g;s/`\([^`]*\)`/<code>\1<\/code>/g;p;q;}' "$1"
}

# index_contents: the search box and a link to every page.
index_contents() {
  echo '<div class="search-widget" role="search">'
  echo '  <label for="manual-search">Search the manual</label>'
  echo '  <input type="search" id="manual-search" placeholder="Type at least 2 characters..." aria-label="Search the manual" autocomplete="off">'
  echo '  <div id="manual-search-results" aria-live="polite"></div>'
  echo '</div>'
  echo '<h2>Table of contents</h2>'
  echo '<nav aria-label="Manual table of contents"><ul>'
  echo "$FILES_LIST" | while IFS= read -r f; do
    local rel_src="${f#$SOURCE_DIR/}"
    local html_link="${rel_src%.md}.html"
    local basename
    basename="$(basename "$f" .md)"
    local title
    title="$(page_title "$f")"
    printf '  <li><a href="%s">%s</a></li>\n' "$html_link" "${title:-$basename}"
  done
  echo '</ul></nav>'
}

index_footer() {
  echo '</main>'
  echo '<footer class="site-footer"><div class="footer-inner">'
  echo "<p>Generated $BUILD_DATE · <a href=\"$REPO_URL\">sebastienrousseau/dotfiles</a> · <a href=\"$REPO_URL/blob/main/LICENSE-APACHE\">Apache-2.0</a> OR <a href=\"$REPO_URL/blob/main/LICENSE-MIT\">MIT</a></p>"
  echo '</div></footer>'
  echo '<script src="../search.js" defer></script>'
  echo '</body></html>'
}

build_html_multi() {
  log "building HTML multi-page"
  write_css
  echo "$FILES_LIST" | while IFS= read -r f; do
    build_page "$f"
  done

  cp "$BUILD_DIR/style.css" "$HTML_DIR/style.css"

  # Multi-page index with search + Apple-style nav
  {
    index_header
    index_contents
    index_footer
  } >"$HTML_DIR/index.html"

  local count
  count=$(find "$HTML_DIR" -name '*.html' | wc -l | tr -d ' ')
  log "  → html/index.html + $count pages"
}

# -----------------------------------------------------------------------------
# EPUB
# -----------------------------------------------------------------------------

build_epub() {
  local out="$BUILD_DIR/dotfiles.epub"
  log "building EPUB"
  pandoc --fail-if-warnings "$MASTER_MD" \
    -f markdown \
    -t epub3 \
    --metadata title="$TITLE" \
    --metadata author="Sebastien Rousseau" \
    --metadata date="$BUILD_DATE" \
    --metadata publisher="EUXIS" \
    --metadata rights="$RIGHTS" \
    --metadata lang="en" \
    --toc \
    --toc-depth=3 \
    -o "$out"
  local sz
  sz=$(file_size "$out")
  log "  → dotfiles.epub ($(human_size "$sz"))"
}

# -----------------------------------------------------------------------------
# PDF with cover page
# -----------------------------------------------------------------------------

build_pdf() {
  if ! $PDF_SUPPORT; then
    warn "skipping PDF (xelatex/tectonic not available)"
    return
  fi
  if $FAST; then
    warn "skipping PDF (--fast mode)"
    return
  fi
  local out="$BUILD_DIR/dotfiles.pdf"
  log "building PDF with cover"
  # Latin Modern has no box-drawing characters, ticks or warning signs: the
  # diagrams came out blank. pandoc reports a missing character as a warning.
  local engine="xelatex"
  have tectonic && engine="tectonic"

  pandoc --fail-if-warnings "$MASTER_MD" \
    -f markdown \
    -t pdf \
    --pdf-engine="$engine" \
    --toc \
    --toc-depth=3 \
    --variable geometry:margin=1in \
    --variable fontsize=10pt \
    --variable colorlinks=true \
    --variable linkcolor=blue \
    --variable documentclass=report \
    --variable mainfont="DejaVu Sans" \
    --variable sansfont="DejaVu Sans" \
    --variable monofont="DejaVu Sans Mono" \
    --variable monofontoptions="Scale=0.8" \
    --variable title-meta="$TITLE" \
    --variable author-meta="Sebastien Rousseau" \
    --variable subject-meta="$SUBTITLE" \
    --variable keywords="dotfiles,chezmoi,macOS,Linux,WSL,AI,MCP" \
    --metadata title="$TITLE" \
    --metadata subtitle="$SUBTITLE" \
    --metadata author="Sebastien Rousseau" \
    --metadata date="$BUILD_DATE — v$VERSION" \
    --metadata lang="en" \
    -o "$out"
  log "  → dotfiles.pdf ($(human_size "$(file_size "$out")"))"
}

# -----------------------------------------------------------------------------
# ASCII text
# -----------------------------------------------------------------------------

build_text() {
  local out="$BUILD_DIR/dotfiles.txt"
  log "building ASCII text"
  pandoc --fail-if-warnings "$MASTER_MD" \
    -f markdown \
    -t plain \
    --toc \
    --toc-depth=3 \
    -o "$out"
  local sz
  sz=$(file_size "$out")
  log "  → dotfiles.txt ($(human_size "$sz"))"
}

# -----------------------------------------------------------------------------
# Compressed archives
# -----------------------------------------------------------------------------

build_archives() {
  log "compressing archives"

  if [[ -f "$BUILD_DIR/dotfiles.html" ]]; then
    gzip -c "$BUILD_DIR/dotfiles.html" >"$BUILD_DIR/dotfiles.html.gz"
    log "  → dotfiles.html.gz ($(human_size "$(file_size "$BUILD_DIR/dotfiles.html.gz")"))"
  fi

  if [[ -d "$HTML_DIR" ]]; then
    tar -czf "$BUILD_DIR/html.tar.gz" -C "$BUILD_DIR" html
    log "  → html.tar.gz ($(human_size "$(file_size "$BUILD_DIR/html.tar.gz")"))"
  fi

  if [[ -f "$BUILD_DIR/dotfiles.txt" ]]; then
    gzip -c "$BUILD_DIR/dotfiles.txt" >"$BUILD_DIR/dotfiles.txt.gz"
    log "  → dotfiles.txt.gz ($(human_size "$(file_size "$BUILD_DIR/dotfiles.txt.gz")"))"
  fi

  tar -czf "$BUILD_DIR/dotfiles-md.tar.gz" -C "$REPO_ROOT/docs" manual
  log "  → dotfiles-md.tar.gz ($(human_size "$(file_size "$BUILD_DIR/dotfiles-md.tar.gz")"))"
}

# -----------------------------------------------------------------------------
# SHA256SUMS
# -----------------------------------------------------------------------------

build_checksums() {
  log "computing SHA256SUMS"
  set -- "$BUILD_DIR"
  if $FAST || ! $PDF_SUPPORT; then
    set -- "$@" --fast
  fi
  if bash "$REPO_ROOT/tools/docs/checksum-manual.sh" "$@" >"$BUILD_DIR/SHA256SUMS.tmp"; then
    mv "$BUILD_DIR/SHA256SUMS.tmp" "$BUILD_DIR/SHA256SUMS"
  else
    rm -f "$BUILD_DIR/SHA256SUMS.tmp"
    die "manual asset checksum generation failed"
  fi
  log "  → SHA256SUMS"
}

# -----------------------------------------------------------------------------
# Landing page — Stow-style with FAQ JSON-LD + Open Graph + search
# -----------------------------------------------------------------------------

build_landing() {
  log "building landing page"
  landing_page >"$BUILD_DIR/index.html"
  log "  → index.html"
}

# -----------------------------------------------------------------------------
# Main
# -----------------------------------------------------------------------------

main() {
  log "building .dotfiles manual v$VERSION"
  log "source: $SOURCE_DIR"
  log "output: $BUILD_DIR"

  build_search_index
  build_html_single
  build_html_multi
  build_epub
  build_pdf
  build_text
  build_archives
  build_checksums
  build_landing

  rm -f "$MASTER_MD"

  log ""
  log "build complete"
  log "  landing:  $BUILD_DIR/index.html"
  log "  formats:  $(ls "$BUILD_DIR" | wc -l | tr -d ' ') files"
  log ""
  log "open locally: /usr/bin/open $BUILD_DIR/index.html"
}

main
