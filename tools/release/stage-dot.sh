#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau

set -euo pipefail

usage() {
  printf 'Usage: %s DESTINATION\n' "$(basename "$0")"
}

[[ $# -eq 1 ]] || {
  usage >&2
  exit 2
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
dest="$1"
dest_name="$(basename "$dest")"
# safe_destination: refuse anything that does not look like a staging/libexec
# directory: this script rm -rf's its destination. Accepted basenames are the
# release layout (dot, dot-<version>), the bundle name, and the
# `make install` libexec name (dotfiles, i.e. $(PREFIX)/lib/dotfiles).
safe_destination() {
  [[ "$dest" != / && "$dest" != . && -n "$dest" &&
    ("$dest_name" == "dot" || "$dest_name" == dot-* || "$dest_name" == "bundle" || "$dest_name" == "dotfiles") ]]
}
safe_destination || {
  printf 'Refusing unsafe destination: %s\n' "$dest" >&2
  exit 2
}

rm -rf "$dest"
mkdir -p "$dest"
# Absolute: the generators below run from the repository, so a relative folder
# given from anywhere else would receive no man pages.
dest="$(cd "$dest" && pwd)"
mkdir -p "$dest"/{bin,lib,share/man/man1,share/zsh/site-functions,share/bash-completion/completions,share/fish/vendor_completions.d}

# stage_commands SRC DEST: the entry points and the archive's Makefile.
stage_commands() {
  local file
  cp "$1/bin/dot" "$1/bin/dot.ps1" "$2/bin/"
  for file in "$1"/bin/dot-*; do
    [[ ! -f "$file" ]] || cp "$file" "$2/bin/"
  done
  cp "$1/tools/release/Makefile.dist" "$2/Makefile"
}
stage_commands "$repo_root" "$dest"

# stage_tree SRC DEST: the licences and readme, the libraries, scripts,
# bundled plugins (P2.1), security data, docs, the startup bench dot doctor
# runs, the cards dot agent and dot mcp check, and the chezmoi source
# (stage_source).
stage_tree() {
  cp -R "$1/lib/dot" "$2/lib/"
  cp -R "$1/scripts" "$1/plugins" "$1/security" "$1/docs" "$1/.well-known" "$2/"
  mkdir -p "$2/benches"
  cp "$1/benches/bench.sh" "$2/benches/"
  cp "$1/.chezmoiroot" "$1/LICENSE-APACHE" "$1/LICENSE-MIT" "$1/README.md" "$1/CHANGELOG.md" "$2/"
  # shellcheck source=stage-source.sh
  source "$1/tools/release/stage-source.sh"
  stage_source "$1" "$2"
}
stage_tree "$repo_root" "$dest"
# stage_completions SRC SHARE: generate the five completions under
# SHARE/completions/<shell>/ and copy bash, zsh and fish where their shells
# look on an FHS install.
stage_completions() {
  local comp="$2/completions"
  mkdir -p "$comp"/{bash,zsh,fish,nushell,powershell}
  python3 "$1/tools/docs/gen_completions.py" --root "$1" --outdir "$comp" >/dev/null
  mv "$comp/dot" "$comp/bash/dot"
  mv "$comp/_dot" "$comp/zsh/_dot"
  mv "$comp/dot.fish" "$comp/fish/dot.fish"
  mv "$comp/completions.nu" "$comp/nushell/completions.nu"
  mv "$comp/dot.ps1" "$comp/powershell/dot.ps1"
  cp "$comp/zsh/_dot" "$2/zsh/site-functions/_dot"
  cp "$comp/bash/dot" "$2/bash-completion/completions/dot"
  cp "$comp/fish/dot.fish" "$2/fish/vendor_completions.d/dot.fish"
}

# The man pages and completions are BUILD PRODUCTS of the command
# registry, generated here so a staged tree never ships one that drifted
# from the CLI it wraps; neither is committed (WP-B3.1, WP-B3.2). Each
# completion goes where its shell looks, and all five under
# share/completions/<shell>/, which `dot cli completion show` prints in a
# tree without the generator.
bash "$repo_root/tools/docs/generate-manpage.sh" --output "$dest/share/man/man1/dot.1" >/dev/null
stage_completions "$repo_root" "$dest/share"

chmod 0755 "$dest/bin/dot" "$dest"/bin/dot-* "$dest/scripts/uninstall.sh"

# stage_help_smoke DEST: a staged archive must be operational without a source
# checkout. One spelling per domain (ADR-020), so a retired name cannot fail
# the stage.
stage_help_smoke() {
  local command
  DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$1/bin/dot" version >/dev/null
  DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$1/bin/dot" help >/dev/null
  for command in apply doctor "doctor status" "doctor perf show" "tool list" theme fleet "cli list" "agent context" tool; do
    # shellcheck disable=SC2086 # a spelling is words
    DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$1/bin/dot" $command --help >/dev/null
  done
}
stage_help_smoke "$dest"
# stage_entry_smoke DEST: --help never reaches a plugin's entry (P2.1), so
# run one for real, in a throwaway HOME; a bundle without plugins/ fails.
stage_entry_smoke() {
  local home
  home="$(mktemp -d)"
  HOME="$home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
    "$1/bin/dot" fleet namespace </dev/null >/dev/null || {
      echo "stage-dot: dot fleet namespace fails from $1" >&2
      return 1
    }
  rm -rf "${home:?}"
}
stage_entry_smoke "$dest"
