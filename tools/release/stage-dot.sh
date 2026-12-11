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
# Refuse anything that does not look like a staging/libexec directory:
# this script rm -rf's its destination. Accepted basenames are the
# release layout (dot, dot-<version>), the bundle name, and the
# `make install` libexec name (dotfiles, i.e. $(PREFIX)/lib/dotfiles).
[[ "$dest" != / && "$dest" != . && -n "$dest" &&
  ("$dest_name" == "dot" || "$dest_name" == dot-* || "$dest_name" == "bundle" || "$dest_name" == "dotfiles") ]] || {
  printf 'Refusing unsafe destination: %s\n' "$dest" >&2
  exit 2
}

rm -rf "$dest"
mkdir -p "$dest"/{bin,lib,share/man/man1,share/zsh/site-functions,share/bash-completion/completions,share/fish/vendor_completions.d}

cp "$repo_root/bin/dot" "$dest/bin/"
for file in "$repo_root"/bin/dot-*; do
  [[ -f "$file" ]] && cp "$file" "$dest/bin/"
done
cp "$repo_root/bin/dot.ps1" "$dest/bin/"
cp "$repo_root/tools/release/Makefile.dist" "$dest/Makefile"
# stage_source SRC DEST: the whole chezmoi source (defaults/, which
# .chezmoiroot names) and the installer with its provisioning scripts, so a
# release unpacked by mise (github:sebastienrousseau/dotfiles) is a source
# chezmoi applies from. A checkout copies its tracked files only (no
# .DS_Store or build output); any other tree is copied whole.
stage_source() {
  if git -C "$1" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    (cd "$1" && git ls-files -z -- defaults install install.sh | tar --null -T - -cf -) |
      tar -xf - -C "$2"
  else
    cp -R "$1/defaults" "$1/install" "$1/install.sh" "$2/"
  fi
}

# stage_tree SRC DEST: the licences and readme, the libraries, scripts,
# bundled plugins (P2.1), security data, docs, the startup bench dot doctor
# runs, and the chezmoi source (stage_source).
stage_tree() {
  cp -R "$1/lib/dot" "$2/lib/"
  cp -R "$1/scripts" "$1/plugins" "$1/security" "$1/docs" "$2/"
  mkdir -p "$2/benches"
  cp "$1/benches/bench.sh" "$2/benches/"
  cp "$1/.chezmoiroot" "$1/LICENSE-APACHE" "$1/LICENSE-MIT" "$1/README.md" "$1/CHANGELOG.md" "$2/"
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

# A staged archive must be operational without a source checkout.
DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$dest/bin/dot" version >/dev/null
DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$dest/bin/dot" help >/dev/null
# One spelling per domain (ADR-020), so a retired name cannot fail the stage.
for command in apply doctor "doctor status" "doctor perf show" "tool list" theme fleet "cli list" "agent context" tool; do
  # shellcheck disable=SC2086 # a spelling is words
  DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 "$dest/bin/dot" $command --help >/dev/null
done
# stage_entry_smoke DEST: --help never reaches a plugin's entry (P2.1), so
# run one for real, in a throwaway HOME; a bundle without plugins/ fails.
stage_entry_smoke() {
  local home
  home="$(mktemp -d)"
  HOME="$home" DOTFILES_NONINTERACTIVE=1 NO_COLOR=1 DOTFILES_SHOW_LOGO=0 \
    "$1/bin/dot" fleet status </dev/null >/dev/null
  rm -rf "$home"
}
stage_entry_smoke "$dest"
