#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# ~/.config/zsh/.zshrc and ~/.gitconfig name the theme too: a theme switch
# renders them, or `dot doctor` reports drift until the next sync, and leaves
# them alone when somebody changed them.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! chezmoi_bin="$(command -v chezmoi)"; then
  echo "SKIP: chezmoi is not installed"
  exit 0
fi
# pwd -P: chezmoi names macOS's /tmp by its real path.
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/theme-shell.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" PLATFORM=Linux
export CHEZMOI_CFG="$WORK/chezmoi.toml" CHEZMOI_SRC="$WORK/src" SRC_DIR="$WORK/src"
export PALETTE_FILE="$HOME/.config/dotfiles/palette.env" THEME_TXN_OPERATION_DIR="$WORK/txn"
unset XDG_CONFIG_HOME XDG_STATE_HOME
mkdir -p "$HOME" "$WORK/txn" "$WORK/src/dot_config/zsh"
printf 'THEME={{ .theme }}\n' >"$WORK/src/dot_config/zsh/dot_zshrc.tmpl"
printf '[delta]\n\tsyntax-theme = {{ .theme }}\n' >"$WORK/src/dot_gitconfig.tmpl"

silent=""
chezmoi() {
  [[ -z "$silent" ]] || return 1
  "$chezmoi_bin" --config "$CHEZMOI_CFG" --source "$CHEZMOI_SRC" --destination "$HOME" \
    --persistent-state "$WORK/state.boltdb" --cache "$WORK/cache" --no-tty "$@"
}
_ok() { :; }
_skip() { :; }
_err() { printf '%s: %s\n' "$1" "$2" >&2; }
source "$REPO_ROOT/plugins/theme/libexec/sync/plan.sh"
source "$REPO_ROOT/plugins/theme/libexec/sync/render.sh"

# switch THEME: record it, as dot-theme-sync does, and render.
switch() {
  printf '[data]\ntheme = "%s"\n' "$1" >"$CHEZMOI_CFG"
  apply_theme_configs
}
zshrc="$HOME/.config/zsh/.zshrc"
printf '[data]\ntheme = "one"\n' >"$CHEZMOI_CFG"
chezmoi apply --force

test_start "a_switch_leaves_no_drift"
switch two
assert_equals "THEME=two" "$(cat "$zshrc")" ".zshrc has the new theme"
assert_contains "syntax-theme = two" "$(cat "$HOME/.gitconfig")" "and so has .gitconfig"
assert_equals "" "$(chezmoi status)" "nothing is left to apply"

test_start "a_file_somebody_changed_is_left_alone"
echo '# mine' >>"$zshrc"
printf '[user]\n\tname = Someone\n' >>"$HOME/.gitconfig"
switch three
assert_equals $'THEME=two\n# mine' "$(cat "$zshrc")" ".zshrc keeps the added line"
assert_contains "name = Someone" "$(cat "$HOME/.gitconfig")" ".gitconfig keeps the added name"

test_start "nor_is_one_chezmoi_cannot_judge"
chezmoi apply --force
silent=1
_theme_unedited "$zshrc"
assert_equals "1" "$?" "a failing status is not a sign that nobody edited it"

print_summary
