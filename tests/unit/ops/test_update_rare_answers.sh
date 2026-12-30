#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Updating and installing when something is missing or refuses: each of these
# is a night an unattended update meets sooner or later. It must stop before it
# changes anything, or say what is left to do.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── dot config update ────────────────────────────────────────────────────────
# update ARGS...: scripts/ops/chezmoi-update.sh in a new home, where chezmoi
# names a release that mise installed. Sets OUT, RC and CALLS.
update() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  mkdir -p "$H/bin" "$H/mise/installs/github-sebastienrousseau-dotfiles/0.2.1/defaults"
  : >"$H/calls"
  [[ -z "${OLD_LOG:-}" ]] || { mkdir -p "$H/state/dot/config/update" && echo "$OLD_LOG" >"$H/state/dot/config/update/last.log"; }
  printf '#!/bin/sh\n[ "$1" != source-path ] || { echo "%s/mise/installs/github-sebastienrousseau-dotfiles/0.2.1/defaults"; exit; }\necho "chezmoi $*" >>"%s/calls"\n' "$H" "$H" >"$H/bin/chezmoi"
  printf '#!/bin/sh\necho "mise $1" >>"%s/calls"\ncase "$1" in latest) echo "$NEWEST" ;; where) echo "%s/new" ;; esac\n' "$H" "$H" >"$H/bin/mise"
  mkdir -p "$H/new" && : >"$H/new/.chezmoiroot"
  if [[ -n "${GATE:-}" ]]; then
    for tool in chezmoi mise; do { cat "$GATE" && tail -n +2 "$H/bin/$tool"; } >"$H/gated" && cat "$H/gated" >"$H/bin/$tool"; done
  fi
  chmod +x "${H:?}/bin/chezmoi" "${H:?}/bin/mise"
  RC=0
  OUT="$(HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/state" XDG_DATA_HOME="$H/data" XDG_RUNTIME_DIR="$H" \
    PATH="$H/bin:$PATH" NEWEST="${NEWEST-0.2.9}" NO_COLOR=1 "$BASH" "$REPO_ROOT/scripts/ops/chezmoi-update.sh" "$@" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$H/calls")"
}
test_start "an_update_refuses_an_option_it_does_not_know"
update --at-once
assert_equals "64|dot: unknown option '--at-once' for 'dot config update'|" "$RC|$OUT|$CALLS" "and starts nothing"

# The chezmoi of mise is a link to mise, which reads the mise.toml of the folder
# it is started in, and refuses to go on when nobody has trusted that.
test_start "an_update_works_in_a_folder_that_mise_does_not_trust"
MISE_REFUSES='[ "$PWD" = "$HOME" ] || { echo "mise ERROR Config files in $PWD/mise.toml are not trusted." >&2; exit 1; }'
printf '#!/bin/sh\n%s\n' "$MISE_REFUSES" >"$WORK/refuses"
GATE="$WORK/refuses" update --dry-run
assert_equals "0" "$RC" "it succeeds"
assert_not_contains "not trusted" "$OUT" "as every tool starts in the home directory"

test_start "a_dry_update_names_the_release_and_installs_nothing"
update --dry-run
assert_equals "0" "$RC" "it succeeds"
assert_contains "Newest release: 0.2.9 (a dry run does not install it)" "$OUT" "names it"
assert_equals "mise latest
chezmoi apply --force --dry-run" "$CALLS" "asks for its name and shows the changes, no more"
assert_false "[[ -e '$H/state/dot/config/update/last.status' ]]" "and is not recorded as an update"
NEWEST="" update --dry-run
assert_equals "1" "$RC" "without a name it fails"
assert_equals "mise latest" "$CALLS" "and shows nothing"

test_start "an_update_without_an_apply_only_installs"
DOTFILES_CHEZMOI_UPDATE_FLAGS=--apply=false NEWEST="" update
assert_equals "1" "$RC" "it fails with the install"
assert_not_contains "chezmoi apply" "$CALLS" "and applies nothing"
assert_equals "1" "$(cat "$H/state/dot/config/update/last.status")" "dot doctor can read that it failed"
DOTFILES_CHEZMOI_UPDATE_FLAGS=--apply=false DOTFILES_INSECURE=1 update
assert_equals "0" "$RC" "it succeeds with the install"
assert_contains "mise use" "$CALLS" "which pins the new release"
assert_not_contains "chezmoi apply" "$CALLS" "and is still not applied"

test_start "the_log_of_an_update_in_the_background_goes_with_the_next_one"
OLD_LOG=old DOTFILES_CHEZMOI_UPDATE_FLAGS=--apply=false DOTFILES_INSECURE=1 update
assert_false "[[ -e '$H/state/dot/config/update/last.log' ]]" "as that one was seen"
OLD_LOG=old update --dry-run
assert_equals "old" "$(cat "$H/state/dot/config/update/last.log")" "and stays after a dry run"

# ── dot system update ────────────────────────────────────────────────────────
test_start "a_checkout_git_cannot_read_is_left_as_it_is"
with_functions plugins/system/libexec/system.sh _upgrade_checkout_is_clean 'mkdir x; GIT_CEILING_DIRECTORIES="$HOME" _upgrade_checkout_is_clean "$HOME/x"'
assert_equals "1" "$RC" "it fails"
assert_contains "git cannot say whether $H/x has changes, so it is left as it is" "$OUT" "and says why"

test_start "tools_that_mise_did_not_install_fail_the_phase"
with_functions plugins/system/libexec/system/upgrade.sh _dot_upgrade_mise 'mise() { :; }; dot_mise_missing() { echo "bat, fd"; }; _dot_upgrade_mise'
assert_equals "1|Not installed: bat, fd. Try again with: cd ~ && mise install" "$RC|$OUT" "and are named"

test_start "a_pin_of_a_release_is_moved_by_the_next_release"
report='ui_info() { echo "$1: $2"; }; chezmoi() { :; }; echo "bat 1 -> 2" >list; dot_source_is_mise() { [[ "$MISE" == 1 ]]; }'
with_functions plugins/system/libexec/system/upgrade.sh dot_upgrade_pin_report "$report; MISE=1; dot_upgrade_pin_report list"
assert_equals "0|Pin bump: bat 1 -> 2
Pins: the next release of the dotfiles can bring them; dot ai update installs what is pinned now" "$RC|$OUT" "from a release"
with_functions plugins/system/libexec/system/upgrade.sh dot_upgrade_pin_report "$report; MISE=0; dot_upgrade_pin_report list"
assert_contains "dot ai update moves them" "$OUT" "from a checkout"

# ── the scheduled job after an update ────────────────────────────────────────
job='source "$ROOT/lib/dot/sdk.sh"; export DOT_SYSTEM_OS=Linux DOT_SYSTEMCTL=ctl; ctl() { echo "$*" >>calls; }
  mkdir -p .local/bin state/dot/system; : >.local/bin/dot; chmod +x .local/bin/dot
  unit="$XDG_CONFIG_HOME/systemd/user/dot-maintenance.service"'
test_start "a_job_of_an_older_release_is_pointed_at_the_launcher"
with_lib plugins/system/libexec/system/schedule.sh "$job"'
  DOT_SYSTEM_DOT=/mise/0.2.1/bin/dot dot_system_schedule_set daily >/dev/null; grep -c /mise/0.2.1 "$unit"
  dot_system_schedule_repair; grep ExecStart "$unit"; cat state/dot/system/schedule; : >calls; dot_system_schedule_repair; wc -c <calls | tr -d " "'
assert_equals "0|1
ExecStart=$H/.local/bin/dot system schedule run
daily
0" "$RC|$OUT" "with the same schedule, and only once"

test_start "no_job_is_made_where_none_was_asked_for"
with_lib plugins/system/libexec/system/schedule.sh "$job"'; dot_system_schedule_repair; ls "$unit" calls 2>/dev/null || true'
assert_equals "0|" "$RC|$OUT" "a machine without one keeps none"
with_lib plugins/system/libexec/system/schedule.sh "$job"'; mkdir -p "${unit%/*}"; echo mine >"$unit"; dot_system_schedule_repair; cat "$unit"'
assert_equals "0|mine" "$RC|$OUT" "and one that dot did not make is left alone"

test_start "without_a_launcher_the_job_runs_this_tree"
with_lib plugins/system/libexec/system/schedule.sh "$job"'; rm .local/bin/dot; _dot_system_dot'
assert_equals "0|$(cd "$REPO_ROOT" && pwd)/bin/dot" "$RC|$OUT" "until chezmoi writes one"

# ── going back ───────────────────────────────────────────────────────────────
test_start "a_release_has_no_git_history_to_go_back_to"
with_lib lib/dot/source-tree.sh 'dot_source_without_git "$HOME/mise/installs/github-sebastienrousseau-dotfiles/0.2.1"'
assert_contains "installed by mise, so there is no git history" "$OUT" "it says so"
assert_contains "dot doctor rollback" "$OUT" "and what to run instead"

test_start "a_launcher_of_no_release_has_nothing_to_keep"
launcher='mise() { echo "$DOT_MISE_SOURCE_TOOL 0.2.1"; }; mkdir -p .local/bin; rc=0'
with_lib lib/dot/mise-source.sh "$launcher"'; dot_mise_launcher_unpinned || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "without a launcher"
with_lib lib/dot/mise-source.sh "$launcher"'; echo "exec /m/installs/github-sebastienrousseau-dotfiles/0.2.1/bin/dot" >.local/bin/dot; dot_mise_launcher_unpinned || rc=$?; echo "$rc"'
assert_equals "0|0.2.1
0" "$RC|$OUT" "and one of a release mise would remove is named"

test_start "a_step_shows_a_spinner_only_where_it_can"
for case in "1 0 yes" "1 1 no" "0 0 no" "0 1 no"; do
  read -r ui still want <<<"$case"
  with_functions scripts/ops/chezmoi-apply.sh _run_step_spins "UI_ENABLED=$ui; ui_motion_ok() { return $still; }; _run_step_spins && echo yes || echo no"
  assert_equals "0|$want" "$RC|$OUT" "gum=$ui motion-off=$still"
done

# ── the installer's functions ────────────────────────────────────────────────
test_start "a_chezmoi_that_cannot_compare_saves_every_managed_file"
with_functions install.sh _files_apply_changes 'chezmoi() { [[ "$1" == managed ]] && echo "$HOME/.zshrc"; }; _files_apply_changes'
assert_equals "0|$H/.zshrc" "$RC|$OUT" "rather than none"

test_start "the_installer_names_the_tools_still_missing"
missing='step() { echo "$1"; }; mise() { :; }; mkdir -p lib/dot; SOURCE_DIR="$HOME"'
with_functions install.sh report_missing_tools "$missing"'; echo "dot_mise_missing() { echo bat; }" >lib/dot/preflight.sh; report_missing_tools'
assert_equals "0|Tools not installed yet: bat. Install them: cd ~ && mise install" "$RC|$OUT" "with the command for them"
with_functions install.sh report_missing_tools "$missing"'; echo "dot_mise_missing() { :; }" >lib/dot/preflight.sh; report_missing_tools'
assert_equals "0|" "$RC|$OUT" "and says nothing when none is"

test_start "a_setup_script_that_died_counts_as_failed"
with_lib install/lib/provision.sh 'mkdir s w; (exit 0) & echo $! >w/fonts.pid; echo "half way" >w/fonts.log
  _provision_collect fonts s w || echo "failed $_PROVISION_RESULT"; cat s/status'
assert_equals "0|half way
failed 1
fonts 1" "$RC|$OUT" "it left no result, and what it printed is shown"

print_summary
