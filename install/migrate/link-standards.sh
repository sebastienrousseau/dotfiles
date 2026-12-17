#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
#
# Links the Gemini CLI and Antigravity global GEMINI.md files to
# ~/Code/GEMINI.md.
#
# Usage: link-standards.sh CODE [HOME_DIR]
#
# ~/Code's standard files (AGENTS.md, GEMINI.md and their siblings) are
# plain copies of the released standards, which chezmoi installs from
# defaults/Code. Nothing links them into a standards clone, since a clone
# can hold unreleased text (decision D1, standards ADR 0007). chezmoi
# replaces a link left by an older version with the file.
#
# When HOME_DIR has ~/.gemini or ~/.gemini/config, each one's GEMINI.md
# becomes a symlink to CODE/GEMINI.md. A missing file, a copy identical to
# it, or a link elsewhere is replaced by the link. A file that differs
# (edited in place) or a directory is kept and named. It never stops the
# apply. defaults/run_onchange_after_35-link-standards.sh.tmpl runs it.

set -euo pipefail

# link_one SRC DST: make DST a symlink to SRC unless that would lose an edit.
link_one() {
  local src="$1" dst="$2"
  if [[ -L "$dst" && "$(readlink "$dst")" == "$src" ]]; then
    : # already linked
  elif [[ -L "$dst" || ! -e "$dst" ]] || { [[ -f "$dst" ]] && cmp -s "$src" "$dst"; }; then
    ln -sfn "$src" "$dst"
    echo "dot: linked ${dst} to ${src}"
  else
    echo "dot: kept ${dst}: it differs from ${src}; remove it to link it" >&2
  fi
}

code="${1:?usage: link-standards.sh CODE [HOME_DIR]}"
home_dir="${2:-}"
src="$code/GEMINI.md"
[[ -n "$home_dir" && -f "$src" ]] || exit 0
for dir in "$home_dir/.gemini" "$home_dir/.gemini/config"; do
  [[ -d "$dir" ]] || continue
  link_one "$src" "$dir/GEMINI.md" || true
done
exit 0
