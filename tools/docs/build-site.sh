#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Build doc.dotfiles.io with ssg and the Opensource theme
# (docs/site/themes/opensource): the documentation pages listed in docs/_toc.yml,
# the landing page from docs/index.md, and the manual under /manual/.
#
# Usage: tools/docs/build-site.sh [--out DIR]
#
# Needs ssg >= 0.0.63 on PATH (or SSG=/path/to/ssg) and python3.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="$REPO_ROOT/_build/site"
SITE_URL="https://doc.dotfiles.io"
MIN_SSG="0.0.63"

_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --out)
        [[ $# -ge 2 ]] || {
          echo "build-site: --out needs a directory" >&2
          exit 64
        }
        OUT="$2"
        shift 2
        ;;
      -h | --help)
        sed -n '4,10p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
      *)
        echo "build-site: unknown argument: $1" >&2
        exit 64
        ;;
    esac
  done
}

_check_ssg() {
  command -v "$SSG" >/dev/null 2>&1 || {
    echo "build-site: ssg not found (install: cargo install ssg --locked, or set SSG=)" >&2
    exit 127
  }
  version="$("$SSG" --version | awk '{print $2}')"
  if [[ "$(printf '%s\n%s\n' "$MIN_SSG" "$version" | sort -V | head -n 1)" != "$MIN_SSG" ]]; then
    echo "build-site: ssg $version is older than $MIN_SSG" >&2
    exit 1
  fi
}

_parse_args "$@"
SSG="${SSG:-ssg}"
_check_ssg

work="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-site.XXXXXX")"
trap 'rm -rf "$work"' EXIT

builder="$REPO_ROOT/tools/docs/build-manual-site.py"
python3 "$builder" prepare-site "$REPO_ROOT/docs" "$work/content"

cat >"$work/ssg.toml" <<EOF
site_name = ".dotfiles"
site_title = ".dotfiles — cross-platform, signed dotfiles"
site_description = "Cross-platform, signed, local-first dotfiles for macOS, Linux, WSL and PowerShell."
base_url = "${SITE_URL}/"
language = "en-GB"
content_dir = "$work/content"
template_dir = "$work/layouts"
output_dir = "$work/out"
EOF
python3 "$REPO_ROOT/tools/docs/site-layouts.py" "$work/layouts"
python3 "$REPO_ROOT/tools/docs/ssg-build.py" "$SSG" "$work"

# The manual is its own ssg build (its own contents and pager) published
# under /manual/ of the same site.
bash "$REPO_ROOT/tools/docs/build-manual-site.sh" --out "$work/out/manual"

# Heading ids, then one link check across the whole site: docs pages,
# the landing page and the manual. Then the favicon.ico, the sitemap of
# canonical page URLs, and no per-page sitemap or robots.txt.
python3 "$REPO_ROOT/tools/docs/finalize-site.py" "$work/out" "$SITE_URL"
# The custom-domain CNAME, and the module registry index `dot registry`
# fetches from the site root (with its minisign signature once one exists),
# and the module archives its entries pin (tools/registry/build_modules.py).
cp -R "$REPO_ROOT"/docs/{CNAME,registry.json*,registry} "$work/out/"

rm -rf "$OUT"
mkdir -p "$(dirname "$OUT")"
mv "$work/out" "$OUT"
echo "site: built with ssg $version into $OUT"
