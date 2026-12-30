#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# A release installed by mise (github:sebastienrousseau/dotfiles) is a whole
# chezmoi source with install.sh inside, and no .git. install.sh run with
# SOURCE_DIR at that install applies from it, as from a checkout: chezmoi's
# sourceDir points there, existing files are backed up, nothing is cloned.
# A SOURCE_DIR with neither .git nor .chezmoiroot still gets the signed
# clone. With SOURCE_DIR unset, the release mise installed is the source even
# beside a ~/.dotfiles checkout; any other copy of install.sh keeps to
# ~/.dotfiles. Runs install.sh end to end against stub chezmoi and git.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

# Through cd: macOS ends TMPDIR in a slash, and install.sh prints a clean path.
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-install-mise.XXXXXX")" && pwd)"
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
  trace_copy "$REPO_ROOT/install.sh" "$M/install.sh"
  : >"$C/log"
  stub "$C/bin" curl 'exit 1'
  stub "$C/bin" chezmoi '
case "$1" in
  status) printf " M %s\n" "$HOME/.zshrc" ;;
  apply) printf "framework\n" >"$HOME/.zshrc" ;;
esac
exit 0'
  stub "$C/bin" git '
if [[ "$1" == "clone" ]]; then dest="${*: -1}"; mkdir -p "$dest/.git" "$dest/defaults"; fi
[[ "$1" == "cat-file" ]] && printf "object x\\ntag %s\\n\\nmessage\\n" "$3"
[[ "$1" == "rev-parse" ]] && echo v0.2.500
exit 0'
}

# run_install <source-dir> [install.sh]: the release's install.sh, or the
# given copy, with SOURCE_DIR set, or unset when source-dir is empty.
run_install() {
  RC=0
  env -u SOURCE_DIR ${1:+"SOURCE_DIR=$1"} \
    TMP_LOG="$C/log" PATH="$C/bin:/usr/bin:/bin" HOME="$C/home" \
    DOTFILES_NONINTERACTIVE=1 DOTFILES_SILENT=1 \
    bash "${2:-$M/install.sh}" >"$C/out" 2>&1 || RC=$?
}
# checkout: a development checkout at ~/.dotfiles.
checkout() {
  mkdir -p "$C/home/.dotfiles/.git" "$C/home/.dotfiles/defaults"
  printf 'defaults\n' >"$C/home/.dotfiles/.chezmoiroot"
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

test_start "a_mise_install_is_the_source_without_being_told"
new_case unset
checkout
run_install ""
assert_equals "0" "$RC" "install.sh succeeds with SOURCE_DIR unset"
assert_equals "$M" "$(source_dir)" "it applies the release it came in, not ~/.dotfiles"

test_start "source_dir_still_wins_over_the_mise_install"
new_case override
checkout
run_install "$C/home/.dotfiles"
assert_equals "$C/home/.dotfiles" "$(source_dir)" "an explicit SOURCE_DIR is used"

test_start "a_copy_outside_mise_keeps_to_dotfiles"
new_case npx
checkout
mkdir -p "$C/npx"
cp "$M/install.sh" "$M/.chezmoiroot" "$C/npx/"
run_install "" "$C/npx/install.sh"
assert_equals "$C/home/.dotfiles" "$(source_dir)" "a temporary copy never becomes the source"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
