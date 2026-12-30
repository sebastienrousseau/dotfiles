#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The profile "beonux" installs the listed files and nothing else.
#
# Beonux puts them into a public image, for every account: a new private file,
# script or download must not get in by itself. The list is written out here a
# second time, so that a change of it is a decision.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi renders the templates"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-beonux.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
H="$W/home"
mkdir -p "$H"

# cz <profile> <flags> <args...>: chezmoi on Linux with that profile and with
# those features on. It only reads.
cz() {
  local f
  printf '[data]\nprofile = "%s"\n[data.features]\n' "$1" >"$W/settings.toml"
  for f in $2; do printf '%s = true\n' "$f" >>"$W/settings.toml"; done
  env -i HOME="$H" PATH="$PATH" DOTFILES_EXTERNALS="${EXTERNALS-}" chezmoi --source "$REPO_ROOT/defaults" --config "$W/settings.toml" --destination "$H" \
    --persistent-state "$W/state.boltdb" --override-data '{"chezmoi":{"os":"linux"}}' "${@:3}"
}

allowed=".bashrc
.config/alacritty/alacritty.toml
.config/bat/config
.config/btop/btop.conf
.config/btop/themes/tokyonight.theme
.config/fish/conf.d/000-perf-cache.fish
.config/fish/conf.d/aliases.fish
.config/fish/conf.d/env.fish
.config/fish/conf.d/functions.fish
.config/fish/conf.d/init.fish
.config/fish/conf.d/zzz-path-cleanup.fish
.config/fish/config.fish
.config/fzf/fzf.zsh
.config/inputrc
.config/ripgrep/ripgreprc
.config/shell/00-core-paths.sh
.config/shell/05-core-safety.sh
.config/shell/40-fzf-defaults.sh
.config/shell/40-ls-colors.sh
.config/shell/50-logic-functions-core.sh
.config/shell/90-ux-aliases.sh
.config/tmux/tmux.conf
.config/zsh/.zprofile
.config/zsh/.zshenv
.config/zsh/.zshrc
.config/zsh/rc.d/00-alias-shims.zsh
.config/zsh/rc.d/10-env.zsh
.config/zsh/rc.d/30-options.zsh
.config/zsh/rc.d/40-bell.zsh
.inputrc
.profile
.zprofile
.zshenv
.zshrc"
every_flag="maintainer linux_desktop dms niri fuzzel foot kanshi zellij extra_runtimes go_dev_tools static_sites infra_tools corral_gitea_mirror"

for flags in "" "$every_flag"; do
  with="$([[ -n "$flags" ]] && echo every_feature || echo no_feature)"
  test_start "only_the_listed_files_with_$with"
  cz beonux "$flags" managed --include files,symlinks >"$W/files" 2>"$W/err"
  assert_equals "$allowed" "$(LC_ALL=C sort "$W/files")" "the list, whatever features are on"

  test_start "no_script_and_no_download_with_$with"
  assert_equals "" "$(cz beonux "$flags" managed --include scripts,externals 2>&1)" "nothing runs, nothing is loaded"
done

test_start "other_profiles_are_not_cut"
assert_true "[[ $(EXTERNALS=0 cz laptop "" managed --include files --exclude externals 2>/dev/null | wc -l) -gt 300 ]]" "a laptop gets all its files"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
