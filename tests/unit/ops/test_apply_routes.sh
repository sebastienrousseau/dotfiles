#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# Every route that applies the dotfiles, with the real chezmoi on a scratch
# source and a scratch home: each saves what it changes, once, and
# `dot doctor rollback` gives the home back as it was. The source carries
# defaults/run_before_00-generation.sh.tmpl, as the real one does, so a route
# that only runs chezmoi is covered too.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

if ! chezmoi --version >/dev/null 2>&1; then
  test_skip "chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

ROLLBACK="$REPO_ROOT/plugins/doctor/libexec/rollback.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-routes.XXXXXX")"
WORK="$(cd "$WORK" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
SYS="$(host_path_without "$WORK/sys" gum chezmoi mise dot nvim)"
mkdir "$WORK/bin"
ln -s "$(command -v chezmoi)" "$WORK/bin/chezmoi"
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
umask 022

# --- The source: release 1, then release 2 on its upstream --------------------
UP="$WORK/upstream"
fixture_git() { git -C "$1" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false -c tag.gpgsign=false "${@:2}"; }
mkdir -p "$UP/defaults/dot_config/app" "$UP/lib"
echo defaults >"$UP/.chezmoiroot"
trace_copy "$REPO_ROOT/defaults/run_before_00-generation.sh.tmpl" "$UP/defaults/"
trace_copy "$REPO_ROOT/lib/dot" "$UP/lib/dot"
echo v1 >"$UP/defaults/dot_bashrc"
echo v1 >"$UP/defaults/dot_config/app/conf"
echo v1 >"$UP/defaults/dot_gone"
git init -q -b main "$UP"
fixture_git "$UP" add -A
fixture_git "$UP" commit -qm one
fixture_git "$UP" tag v1
git clone -q "$UP" "$WORK/source1" # knows release 1 only
echo v2 >"$UP/defaults/dot_bashrc"
git -C "$UP" rm -q --cached defaults/dot_gone
rm "$UP/defaults/dot_gone"
echo .gone >"$UP/defaults/.chezmoiremove"
mv "$UP/defaults/dot_config/app/conf" "$UP/defaults/dot_config/app/private_conf"
echo added >"$UP/defaults/dot_config/app/added"
fixture_git "$UP" add -A
fixture_git "$UP" commit -qm two
git clone -q "$UP" "$WORK/source2"

# in_home COMMAND...: run it in the sandbox; sets RC and OUT.
EXTRA=()
in_home() {
  RC=0
  OUT="$(cd "$H" && env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" DOTFILES_DIR="$H/.local/share/chezmoi" \
    XDG_STATE_HOME="$H/.local/state" XDG_DATA_HOME="$H/.local/share" XDG_RUNTIME_DIR="$WORK" \
    PATH="$WORK/bin:$SYS" TERM=dumb NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 \
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 \
    DOTFILES_SNAPSHOT_ON_APPLY=0 DOTFILES_POST_APPLY_REPAIR=0 DOTFILES_PREWARM_ON_APPLY=0 \
    DOTFILES_CHEZMOI_STATUS=0 ${EXTRA[@]+"${EXTRA[@]}"} "$@" </dev/null 2>&1)" || RC=$?
}
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
home_is() {
  local p
  (cd "$H" && find . \( -path ./.local -o -path ./.config/chezmoi -o -path ./.cache \) -prune -o -print | LC_ALL=C sort) |
    while IFS= read -r p; do
      [[ -f "$H/$p" ]] && printf '%s %s %s\n' "$p" "$(mode_of "$H/$p")" "$(cat "$H/$p")" || printf '%s/\n' "$p"
    done
}
generations() { find "$H/.local/share/dotfiles/backups" -mindepth 1 -maxdepth 1 -name "backup_*${1:-}" 2>/dev/null | grep -c .; }

# new_home N: H, a home that runs release 1 and has source N in place.
new_home() {
  H="$WORK/home"
  rm -rf "${H:?}"
  mkdir -p "$H/.local/share"
  cp -Rp "$WORK/source1" "$H/.local/share/chezmoi"
  EXTRA=(DOTFILES_BACKUP_ON_APPLY=0)
  in_home chezmoi apply --force
  EXTRA=()
  if [[ "$1" == 2 ]]; then
    rm -rf "${H:?}/.local/share/chezmoi"
    cp -Rp "$WORK/source2" "$H/.local/share/chezmoi"
  fi
  BEFORE="$(home_is)"
}

# route NAME COMMAND...: COMMAND brings release 2, and one rollback goes back.
route() {
  local name="$1"
  shift
  test_start "$name"
  in_home "$@"
  assert_equals "0" "$RC" "the apply runs"
  [[ "$RC" == 0 ]] || printf '%s\n' "$OUT"
  assert_equals "v2 added" "$(cat "$H/.bashrc" "$H/.config/app/added" | tr '\n' ' ' | sed 's/ $//')" "and brings release 2"
  assert_equals "1" "$(generations)" "one generation, not two"
  in_home bash "$ROLLBACK" --force
  assert_equals "0" "$RC" "the rollback runs"
  assert_equals "$BEFORE" "$(home_is)" "and the home is exactly as before"
}

new_home 2
route "chezmoi_apply" chezmoi apply --force
assert_equals "$(printf '%s\n' "$BEFORE" | grep -c '\.gone 644 v1')" "1" "(the file .chezmoiremove deleted was one of them)"
new_home 2
route "dot_config_apply" bash "$REPO_ROOT/scripts/ops/chezmoi-apply.sh"
new_home 1
route "dot_config_update" bash "$REPO_ROOT/scripts/ops/chezmoi-update.sh"
# What the Dotfiles phase of `dot system update` runs (_upgrade_dotfiles).
new_home 1
route "dot_system_update" chezmoi update --no-tty
new_home 2
route "the_installer" bash -c 'source "$1"; chezmoi_apply --force' _ "$REPO_ROOT/install.sh"
new_home 2
route "chezmoi_init_apply" chezmoi init --apply --force
# Older and foreign sources have no hook, so these two save the files themselves.
new_home 1
rm "$H/.local/share/chezmoi/defaults/run_before_00-generation.sh.tmpl"
fixture_git "$H/.local/share/chezmoi" commit -qam "a source without the hook"
fixture_git "$H/.local/share/chezmoi" tag old
printf 'mine\n' >"$H/.bashrc"
BEFORE="$(home_is)"
test_start "restore_from_a_git_ref_without_the_hook"
echo later >"$H/.local/share/chezmoi/defaults/dot_config/app/conf"
fixture_git "$H/.local/share/chezmoi" commit -qam later
EXTRA=(DOTFILES_CHEZMOI_APPLY_FLAGS=)
in_home bash "$ROLLBACK" git-reset --force
assert_equals "0 v1" "$RC $(cat "$H/.bashrc")" "git-reset applies the older source"
assert_equals "1" "$(generations _pre_git_reset)" "and saved the home first"
in_home bash "$ROLLBACK" --force
assert_equals "$BEFORE" "$(home_is)" "so a rollback gives it back"

# A cp that fails, as on a full disk.
test_start "an_account_without_a_source_has_nothing_to_apply"
KEPT="$H"
H="$WORK/no-source"
mkdir -p "$H"
echo mine >"$H/.bashrc"
in_home bash "$REPO_ROOT/scripts/ops/chezmoi-apply.sh"
assert_equals "1" "$RC" "it fails"
assert_contains "nothing to apply" "$OUT" "and says why"
assert_contains "dot config init" "$OUT" "and what sets it up"
assert_not_contains "DOTFILES_BACKUP_ON_APPLY" "$OUT" "it does not advise to go without a backup"
assert_not_contains "no such file" "$OUT" "nor shows chezmoi's own error"
assert_equals "mine" "$(cat "$H/.bashrc")" "nothing changed"
in_home bash "$REPO_ROOT/scripts/ops/chezmoi-apply.sh" --source="$WORK/source1/defaults" --dry-run
assert_not_contains "nothing to apply" "$OUT" "a source on the command line is used"
H="$KEPT"

test_start "nothing_is_applied_when_it_cannot_be_saved"
printf '#!/bin/sh\necho "No space left on device" >&2\nexit 1\n' >"$WORK/bin/cp"
chmod +x "${WORK:?}/bin/cp"
# The branch the first reset kept is named after the second it ran in.
fixture_git "$H/.local/share/chezmoi" for-each-ref --format='delete %(refname)' refs/heads/rollback-backup |
  fixture_git "$H/.local/share/chezmoi" update-ref --stdin
in_home bash "$ROLLBACK" git-reset --force
assert_equals "1" "$RC" "git-reset fails"
assert_contains "could not be saved" "$OUT" "and says why"
assert_equals "$BEFORE" "$(home_is)" "the home is as it was"
EXTRA=()

test_start "dot_config_init_of_a_source_without_the_hook"
git -C "$H/.local/share/chezmoi" checkout -q -b main 2>/dev/null
git clone -q "$H/.local/share/chezmoi" "$WORK/foreign"
rm -rf "${H:?}/.local/share/chezmoi" "$H/.config/chezmoi" # chezmoi was never here
EXTRA=(GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.$WORK/foreign.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/alice/dotfiles.git)
in_home bash "$REPO_ROOT/plugins/config/libexec/init.sh" alice --yes
assert_equals "1 $BEFORE" "$RC $(home_is)" "when the home cannot be saved, it applies nothing"
assert_contains "nothing was applied" "$OUT" "and says so"
rm -rf "${WORK:?}/bin/cp" "${H:?}/.local/share/chezmoi" "${H:?}/.config/chezmoi"
in_home bash "$REPO_ROOT/plugins/config/libexec/init.sh" alice --yes
EXTRA=()
assert_equals "0 v1 1" "$RC $(cat "$H/.bashrc") $(generations _pre_init)" "it applies, and saved the home first"
in_home bash "$ROLLBACK" --force
assert_equals "$BEFORE" "$(home_is)" "so a rollback gives it back"

# --- The first install, over a home that had its own files --------------------
test_start "the_first_install"
new_home 2
rm -rf "$H/.bashrc" "$H/.config" "$H/.gone"
printf 'my own\n' >"$H/.bashrc"
BEFORE="$(home_is)"
in_home chezmoi apply --force
assert_equals "v2" "$(cat "$H/.bashrc")" "replaces them"
in_home bash "$ROLLBACK" --force
assert_equals "$BEFORE" "$(home_is | grep -v '^\./\.config/$')" "they come back and the rest goes"
assert_equals "chezmoi" "$(ls "$H/.config")" "apart from .config, which holds chezmoi's own state"
assert_contains "Kept $H/.config" "$OUT" "and is named"

# --- What is not saved, or not applied ------------------------------------------
test_start "an_apply_that_changes_nothing_saves_nothing"
new_home 1
in_home chezmoi apply --force
assert_equals "0 0" "$RC $(generations)" "chezmoi apply"
in_home bash "$REPO_ROOT/scripts/ops/chezmoi-apply.sh"
assert_equals "0 0" "$RC $(generations)" "dot config apply"

test_start "a_target_after_a_double_dash_is_applied_and_only_it_is_saved"
new_home 2
in_home bash "$REPO_ROOT/scripts/ops/chezmoi-apply.sh" -- "$H/.bashrc"
assert_equals "0 v2" "$RC $(cat "$H/.bashrc")" "applied"
echo own >"$H/.config/app/added" # not part of that apply, so not to be removed
in_home bash "$ROLLBACK" --force
assert_equals "v1 own" "$(cat "$H/.bashrc" "$H/.config/app/added" | tr '\n' ' ' | sed 's/ $//')" "only that file goes back"

test_start "a_plain_chezmoi_apply_stops_when_it_cannot_save"
new_home 2
mkdir -p "$H/.local/share/dotfiles"
: >"$H/.local/share/dotfiles/backups" # a file: no directory can be made there
in_home chezmoi apply --force
assert_not_equals "0" "$RC" "it fails"
assert_contains "apply stopped before changing anything" "$OUT" "with the reason"
assert_equals "$BEFORE" "$(home_is)" "and nothing has changed"

test_start "a_source_without_its_library_stops"
new_home 2
rm "$H/.local/share/chezmoi/lib/dot/generations.sh"
in_home chezmoi apply --force
assert_not_equals "0" "$RC" "it fails"
assert_contains "generations.sh is missing" "$OUT" "with the reason"
assert_equals "$BEFORE" "$(home_is)" "and nothing has changed"

test_start "an_apply_to_another_directory_is_not_saved_and_says_so"
new_home 2
mkdir "$WORK/elsewhere"
in_home chezmoi --destination "$WORK/elsewhere" apply --force
assert_equals "0 v2" "$RC $(cat "$WORK/elsewhere/.bashrc")" "it applies"
assert_contains "nothing saved for a rollback: this apply writes to $WORK/elsewhere" "$OUT" "and says so"
assert_equals "0 $BEFORE" "$(generations) $(home_is)" "the home and its backups are untouched"

print_summary
