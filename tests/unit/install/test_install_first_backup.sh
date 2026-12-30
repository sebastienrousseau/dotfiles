#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# A first install backs up the user's dotfiles before chezmoi overwrites
# them. The backup used to run before the source was cloned, when chezmoi
# had no config and so listed nothing, and the first `chezmoi apply` then
# replaced the user's files with no copy kept. install.sh runs here against
# a stubbed git (the clone makes a source tree) and a stubbed chezmoi
# (`status` says that it changes ~/.zshrc and ~/.gitconfig; `apply` does).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d -t dot-install-backup.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

# stub <dir> <name> <body>: an executable stub that also logs its call.
stub() {
  printf '#!/usr/bin/env bash\nprintf "%s %%s\\n" "$*" >>"$TMP_LOG"\n%s\n' "$2" "$3" >"$1/$2"
  chmod +x "$1/$2"
}

# new_case NAME: a case directory with a HOME, install.sh and the stubs.
new_case() {
  C="$WORK/$1"
  mkdir -p "$C/bin" "$C/home"
  trace_copy "$REPO_ROOT/install.sh" "$C/install.sh"
  : >"$C/log"
  stub "$C/bin" curl 'exit 1'
  stub "$C/bin" git '
if [[ "$1" == "clone" ]]; then
  dest="${*: -1}"
  mkdir -p "$dest/.git" "$dest/defaults" "$dest/lib/dot"
  cp "$REAL_LIB/preflight.sh" "$dest/lib/dot/"
  printf "profile = \"default\"\n" >"$dest/defaults/.chezmoidata.toml"
fi
[[ "$1" == "describe" ]] && exit 1
[[ "$1" == "cat-file" ]] && printf "object x\\ntag %s\\n\\nmessage\\n" "$3"
[[ "$1" == "rev-parse" ]] && echo v0.2.500
exit 0'
  stub "$C/bin" chezmoi '
case "$1" in
  managed) printf "%s\n" "$HOME/.zshrc" "$HOME/.gitconfig" "$HOME/.config" "$HOME/.same" ;;
  status)
    [[ ! -e "$HOME/.no-status" ]] || exit 1
    grep -qx framework "$HOME/.zshrc" 2>/dev/null ||
      printf "MM %s\n A %s\n M %s\n R %s\n" "$HOME/.zshrc" "$HOME/.new" "$HOME/.gitconfig" "$HOME/run.sh" ;;
  apply) printf "framework\n" >"$HOME/.zshrc"; printf "framework\n" >"$HOME/.gitconfig" ;;
esac
exit 0'
}

# run_install: install.sh with the case's stubs first on PATH and its HOME.
run_install() {
  RC=0
  REAL_LIB="$REPO_ROOT/lib/dot" TMP_LOG="$C/log" PATH="$C/bin:/usr/bin:/bin" HOME="$C/home" \
    DOTFILES_NONINTERACTIVE=1 DOTFILES_SILENT="${SILENT:-1}" \
    bash "$C/install.sh" >"$C/out" 2>&1 || RC=$?
}

# backup_of FILE: the backed-up copy of ~/FILE, if any.
backup_of() {
  local d
  for d in "$C"/home/.dotfiles.bak.*; do
    [[ -f "$d/$1" ]] && cat "$d/$1"
  done
}

test_start "a_first_install_backs_up_what_apply_overwrites"
new_case first
printf 'mine\n' >"$C/home/.zshrc"
printf 'my identity\n' >"$C/home/.gitconfig"
printf 'same\n' >"$C/home/.same"
mkdir -p "$C/home/.config/keep"
run_install
assert_equals "0" "$RC" "install.sh succeeds"
assert_equals "framework" "$(cat "$C/home/.zshrc")" "apply wrote the framework's ~/.zshrc"
assert_equals "mine" "$(backup_of .zshrc)" "and the user's own is in the backup"
assert_equals "my identity" "$(backup_of .gitconfig)" "so is ~/.gitconfig"
assert_equals "drwx------" "$(ls -ld "$C"/home/.dotfiles.bak.* | cut -c1-10)" "in a directory nobody else can read"
assert_equals "" "$(backup_of .same)" "a file that stays as it is is not copied"
assert_contains "Backed up 2 files" "$(cat "$C/out")" "and the user is told how many"
assert_contains "chezmoi apply --force --no-tty" "$(cat "$C/log")" "a non-interactive install applies without prompting"

test_start "a_second_run_that_changes_nothing_adds_no_folder"
# The folder is named by the second: give the next run another one.
for d in "$C"/home/.dotfiles.bak.*; do mv "$d" "$C/home/.dotfiles.bak.first"; done
run_install
assert_equals "0" "$RC" "install.sh succeeds"
assert_equals "1" "$(find "$C/home" -maxdepth 1 -name '.dotfiles.bak.*' | wc -l | tr -d ' ')" "the first run's copy is the only one"

test_start "without_an_answer_from_chezmoi_every_managed_file_is_copied"
new_case unsure
printf 'mine\n' >"$C/home/.zshrc"
printf 'same\n' >"$C/home/.same"
: >"$C/home/.no-status"
run_install
assert_equals "mine same" "$(backup_of .zshrc) $(backup_of .same)" "rather one too many than one too few"

test_start "tools_that_are_missing_are_named"
new_case tools
printf 'original\n' >"$C/home/.zshrc"
stub "$C/bin" mise '[[ "$*" != "ls --missing" ]] || printf "hyperfine 1.0 (missing)\nbat 2 (missing)\n"'
SILENT=0 run_install
assert_contains "Tools not installed yet: hyperfine, bat. Install them: cd ~ && mise install" "$(cat "$C/out")" "with the command"

test_start "a_home_with_nothing_to_overwrite_keeps_no_backup"
new_case empty
run_install
assert_equals "0" "$RC" "install.sh succeeds"
assert_equals "" "$(find "$C/home" -maxdepth 1 -name '.dotfiles.bak.*' -print)" "no empty backup directory is left"
assert_contains "Nothing to back up" "$(cat "$C/out")" "and the user is told"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
