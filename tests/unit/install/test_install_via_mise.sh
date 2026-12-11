#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# A release installed by mise (github:sebastienrousseau/dotfiles) is a whole
# chezmoi source with install.sh inside, and no .git. install.sh run with
# SOURCE_DIR at that install applies from it, as from a checkout: chezmoi's
# sourceDir points there, existing files are backed up, nothing is cloned.
# A SOURCE_DIR with neither .git nor .chezmoiroot still gets the signed
# clone. Runs install.sh end to end against stub chezmoi and git.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-install-mise.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# stub <dir> <name> <body>: an executable stub that also logs its call.
stub() {
  printf '#!/usr/bin/env bash\nprintf "%s %%s\\n" "$*" >>"$TMP_LOG"\n%s\n' "$2" "$3" >"$1/$2"
  chmod +x "$1/$2"
}

# new_case NAME: a case with a HOME, a mise-style install of the release
# (install.sh inside, .chezmoiroot, no .git) and the stubs.
new_case() {
  C="$WORK/$1"
  M="$C/home/.local/share/mise/installs/github-sebastienrousseau-dotfiles/0.2.568"
  mkdir -p "$C/bin" "$M/defaults"
  printf 'defaults\n' >"$M/.chezmoiroot"
  cp "$REPO_ROOT/install.sh" "$M/install.sh"
  : >"$C/log"
  stub "$C/bin" curl 'exit 1'
  stub "$C/bin" chezmoi '
case "$1" in
  managed) printf "%s\n" "$HOME/.zshrc" ;;
  apply) printf "framework\n" >"$HOME/.zshrc" ;;
esac
exit 0'
  stub "$C/bin" git '
if [[ "$1" == "clone" ]]; then dest="${*: -1}"; mkdir -p "$dest/.git" "$dest/defaults"; fi
[[ "$1" == "rev-parse" ]] && echo v0.2.500
exit 0'
}

# run_install <source-dir>: the release's install.sh with SOURCE_DIR set.
run_install() {
  RC=0
  TMP_LOG="$C/log" PATH="$C/bin:/usr/bin:/bin" HOME="$C/home" SOURCE_DIR="$1" \
    DOTFILES_NONINTERACTIVE=1 DOTFILES_SILENT=1 \
    bash "$M/install.sh" >"$C/out" 2>&1 || RC=$?
}
source_dir() { sed -n 's/^sourceDir = "\(.*\)"$/\1/p' "$C/home/.config/chezmoi/chezmoi.toml" 2>/dev/null; }
backup_of() {
  local d
  for d in "$C"/home/.dotfiles.bak.*; do [[ -f "$d/$1" ]] && cat "$d/$1"; done
}

test_start "a_mise_install_of_the_release_is_applied_in_place"
new_case mise
printf 'mine\n' >"$C/home/.zshrc"
run_install "$M"
assert_equals "0" "$RC" "install.sh succeeds"
assert_equals "$M" "$(source_dir)" "chezmoi's sourceDir is mise's install"
assert_contains "chezmoi apply --force --no-tty" "$(cat "$C/log")" "it applies from there"
assert_not_contains "git clone" "$(cat "$C/log")" "with no clone"
assert_equals "mine" "$(backup_of .zshrc)" "and backs up what apply overwrites"

test_start "a_dir_without_a_source_still_gets_the_signed_clone"
new_case empty
run_install "$C/home/.dotfiles"
assert_contains "git clone" "$(cat "$C/log")" "an empty SOURCE_DIR is cloned into"
assert_equals "$C/home/.dotfiles" "$(source_dir)" "and applied from"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
