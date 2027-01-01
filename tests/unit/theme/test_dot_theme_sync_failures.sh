#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot-theme-sync when something is missing or fails: a theme switch that
# cannot finish is rolled back, an application that cannot be reloaded is
# reported and does not stop the switch. Every command is a stub; see
# tests/framework/theme_sync_fixture.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/theme_sync_fixture.sh"
APP_PID=""
trap 'kill "$APP_PID" 2>/dev/null; rm -rf "${WORK:?}"' EXIT

START="fix-dark fix dark dark"
# assert_rolled_back WHAT: the switch failed and the old theme is active.
assert_rolled_back() {
  assert_equals 1 "$RC" "$1: exit status"
  assert_equals "$START" "$(ts_active)" "$1: the previous theme is active again"
  assert_contains '"status": "rolled_back"' "$(cat "$TXNS"/*/journal.json 2>/dev/null)" "$1: the journal records the rollback"
  assert_empty "$(ls "$WORK/lock")" "$1: the lock is released"
}

# ---------------------------------------------------------------------------
# Where the dotfiles are, and what is active
# ---------------------------------------------------------------------------
test_start "a_missing_source_directory_is_an_error"
ts_run CHEZMOI_SOURCE_DIR= -- --help
assert_equals 1 "$RC" "no dotfiles, no run"
assert_contains "error: dotfiles source directory not found" "$OUT" "the error says what is missing"

test_start "the_source_is_found_in_its_default_places"
mkdir -p "$H/.local/share"
cp -R "$SRC" "$H/.local/share/chezmoi"
ts_run CHEZMOI_SOURCE_DIR= -- fix-light --plan
assert_equals 0 "$RC" "the chezmoi default directory is used"
assert_contains "fix-light (light)" "$OUT" "with its themes"
mkdir -p "$H/.dotfiles/sub"
cp -R "$SRC/." "$H/.dotfiles/sub"
printf 'sub\n' >"$H/.dotfiles/.chezmoiroot"
sed 's/fix-light/other-light/' "$THEMES" >"$H/.dotfiles/sub/.theme-manifest/themes.toml"
ts_run CHEZMOI_SOURCE_DIR= -- other-light --plan
assert_equals 0 "$RC" "the .dotfiles directory comes first, and its .chezmoiroot is followed"
assert_contains "other-light (light)" "$OUT" "to the themes below it"

test_start "family_and_mode_are_derived_from_the_theme_name"
fixture_reset
printf 'theme = "fix-light"\n' >"$SRC/.chezmoidata.toml"
assert_equals "fix-light fix light light" "$(ts_active)" "a light theme with nothing else recorded"
printf 'theme = "fix-dark"\n' >"$SRC/.chezmoidata.toml"
assert_equals "$START" "$(ts_active)" "a dark theme with nothing else recorded"

test_start "without_a_manifest_the_name_alone_decides"
fixture_reset
rm "$THEMES"
ts_run -- lone-light --force
assert_equals 0 "$RC" "the switch works"
assert_equals "lone-light lone light light" "$(ts_active)" "family and mode come from the name"
assert_contains "no nvim colorscheme for theme 'lone-light'" "$OUT" "Neovim is skipped, with the reason"
mkdir -p "$H/.config/firefox"
: >"$H/.config/firefox/user.js"
ts_run -- lone-light --force
assert_contains "light via Firefox" "$OUT" "the browsers are told it is a light one"

test_start "a_theme_without_a_family_belongs_to_its_own_name"
fixture_reset
printf '\n[themes.bare-dark]\nmode = "dark"\n[themes.bare-light]\nmode = "light"\n' >>"$THEMES"
for name in bare-dark bare-light; do
  assert_equals "bare" "$(ts_run -- "$name" --plan --json && printf '%s' "$OUT" | python3 -c '
import json, sys
print(json.load(sys.stdin)["desired"]["family"])')" "the plan for $name"
  ts_run -- "$name"
  assert_equals "$name bare ${name#bare-} ${name#bare-}" "$(ts_active)" "and what is stored"
done

# ---------------------------------------------------------------------------
# Command line
# ---------------------------------------------------------------------------
test_start "the_plan_lists_what_would_change"
fixture_reset
: >"$H/.config/starship.toml"
ts_run -- fix-light --plan
assert_equals 0 "$RC" "a plan succeeds"
assert_contains "fix-light (light)" "$OUT" "it names the theme"
assert_contains "2 installed target(s)" "$OUT" "it counts the state file and the one installed config"
assert_equals "$H/.config/starship.toml" "$(ts_run -- fix-light --plan --json && printf '%s' "$OUT" | python3 -c '
import json, sys
print(*[c["target"] for c in json.load(sys.stdin)["changes"] if "starship" in c["target"]])')" "the JSON plan lists the config"
assert_contains "no writes, reloads, or network access" "$OUT" "it says it is only a preview"
assert_equals "" "$(calls chezmoi)" "nothing is rendered"
assert_equals "$START" "$(ts_active)" "nothing is switched"

test_start "the_json_plan_describes_every_change"
fixture_reset
mkdir -p "$H/.claude" "$H/.config/DankMaterialShell"
echo a >"$H/.config/starship.toml"
echo b >"$H/.claude/settings.json"
echo c >"$H/.config/DankMaterialShell/settings.json"
ts_run -- fix-light --plan --json
got="$(printf '%s' "$OUT" | python3 -c '
import hashlib, json, os, sys
def state(c):
    if "before_hash" not in c:
        return "-"
    return "same" if c["before_hash"] == hashlib.sha256(open(c["target"], "rb").read()).hexdigest() else "differs"
for c in json.load(sys.stdin)["changes"]:
    if c["adapter"] != "theme-state":
        print(c["adapter"], os.path.basename(c["target"]), c["kind"], c["required"], state(c), c.get("reload", "-"), sep=", ")')"
assert_equals 'chezmoi, starship.toml, file, True, same, -
ai-provider, settings.json, file, False, same, -
desktop-shell, settings.json, file, False, same, -
ghostty, running Ghostty instances, ipc, False, -, reload-config/SIGUSR2
kitty, running Kitty instances, ipc, False, -, SIGUSR1
tmux, running tmux server, ipc, False, -, source-file
desktop, Linux appearance, desktop, False, -, platform adapter
wallpaper, fix, desktop, False, -, wallpaper adapter
browsers, installed browsers, ipc, False, -, appearance inheritance
nvim, running Neovim servers, ipc, False, -, remote-expr' "$got" "only what is installed, with its hash and whether it may fail"

test_start "the_json_plan_warns_without_chezmoi"
rm "${WORK:?}/stubs/chezmoi"
ts_run -- fix-light --plan --json
assert_equals "CHEZMOI_NOT_FOUND" \
  "$(printf '%s' "$OUT" | python3 -c 'import json, sys; print(json.load(sys.stdin)["warnings"][0]["code"])')" \
  "the missing renderer is a warning"

test_start "an_apply_without_chezmoi_is_rolled_back"
ts_run -- fix-light
assert_contains "not installed" "$OUT" "the missing renderer is named"
assert_equals 1 "$RC" "and the command fails"
assert_rolled_back "no chezmoi"

test_start "lock_timeout_is_checked"
fixture_reset
ts_run -- fix-light --lock-timeout
assert_equals 1 "$RC" "a missing value fails"
assert_contains "--lock-timeout requires seconds" "$OUT" "and says what is missing"
ts_run -- fix-light --lock-timeout=soon
assert_equals 1 "$RC" "a value that is no number fails"
assert_contains "invalid lock timeout: soon" "$OUT" "and names it"
assert_equals "$START" "$(ts_active)" "neither switches the theme"

ts_run -- fix-light --lock-timeout 5
assert_equals 0 "$RC" "seconds are accepted"
assert_equals "fix-light fix light light" "$(ts_active)" "and the theme is switched"

test_start "nothing_to_render_is_not_a_failure"
fixture_reset
stub chezmoi <<<'exit 0'
ts_run -- fix-light
assert_equals 0 "$RC" "a host with no managed theme config can switch"
assert_contains "no managed configs found" "$OUT" "and is told so"

# The summary carries what each step reported, from the parallel run and from
# the one DOT_THEME_SEQUENTIAL=1 asks for, which has DMS right after the desktop.
test_start "the_summary_names_every_app_once"
fixture_reset
stub kitty <<<'exit 0'
mkdir -p "$H/.config/kitty"
ts_run -- fix-light
assert_contains "Skipped: ghostty, kitty, tmux, niri, desktop, wallpaper, browsers, nvim, dms" "$OUT" "in parallel"
ts_run DOT_THEME_SEQUENTIAL=1 -- fix-dark
assert_contains "Skipped: ghostty, kitty, tmux, niri, desktop, dms, wallpaper, browsers, nvim" "$OUT" "one after the other"
assert_contains "no running apps to reload" "$OUT" "and none was reloaded"

test_start "dms_follows_the_theme_on_linux"
fixture_reset
stub dms <<<'exit 0'
ts_run -- fix-light
assert_contains "settings updated" "$OUT" "it is told"
ts_run FAKE_OS=Darwin -- fix-dark
assert_contains "not Linux" "$OUT" "and is no concern of a Mac"

test_start "a_recorded_theme_that_is_gone_is_an_error"
fixture_reset
printf 'theme = "gone-dark"\ntheme_family = "gone"\ntheme_mode = "dark"\n' >"$SRC/.chezmoidata.toml"
ts_run -- --force
assert_equals 1 "$RC" "syncing it fails"
assert_contains "theme 'gone-dark'" "$OUT" "and names it"
assert_not_contains "Done" "$OUT" "and nothing is reported done"

# The theme is checked before the wait for the lock, and may change in it.
test_start "a_theme_that_goes_during_the_wait_for_the_lock_is_an_error"
fixture_reset
lock="$WORK/lock/dot-theme-$(id -u).lock.d"
sh -c 'mkdir "$1" && echo "pid=$$" >"$1/owner" && sleep 1.5 &&
  sed "s/fix-dark/gone-dark/" "$2" >"$2.new" && mv "$2.new" "$2" && rm -rf "$1"' _ "$lock" "$SRC/.chezmoidata.toml" &
until [[ -s "$lock/owner" ]]; do sleep 0.1; done
ts_run -- --force --lock-timeout 20
wait
assert_equals 1 "$RC" "syncing it fails"
assert_contains "theme 'gone-dark'" "$OUT" "and names it"
assert_equals "" "$(calls chezmoi | grep '^apply')" "nothing is rendered"

test_start "a_history_that_cannot_be_written_does_not_fail_the_switch"
fixture_reset
stub mv <<STUB
[[ "\${!#}" != */theme-history ]] || exit 1
exec "$(type -P mv)" "\$@"
STUB
ts_run -- fix-light
assert_equals "0 fix-light fix light light" "$RC $(ts_active)" "the theme is active"
assert_contains "Done" "$OUT" "and the switch is reported done"
assert_empty "$(ls "$WORK/tmp")" "no temporary file is left"

test_start "an_empty_argument_is_ignored"
fixture_reset
ts_run -- "" fix-dark
assert_equals 0 "$RC" "the theme after it is used"
assert_contains "already active" "$OUT" "and is found active already"

# ---------------------------------------------------------------------------
# A switch that cannot finish
# ---------------------------------------------------------------------------
test_start "a_config_that_does_not_render_rolls_back"
fixture_reset
: >"$H/.config/starship.toml"
ts_run "FAKE_CHEZMOI_FAIL=apply --dry-run*" -- fix-light
assert_contains "apply exited 3" "$OUT" "chezmoi's exit status is shown"
assert_contains "stub: template error" "$OUT" "with its own message"
assert_contains "required theme configuration failed to render" "$OUT" "and what it means"
assert_not_contains "apply --force" "$(calls chezmoi)" "the real apply never runs"
assert_rolled_back "render failure"

test_start "a_state_file_that_cannot_be_written_rolls_back"
fixture_reset
stub mv <<STUB
[[ "\${!#}" != "\$HOME/.config/chezmoi/"* ]] || exit 1
exec "$(type -P mv)" "\$@"
STUB
ts_run -- fix-light
assert_contains "failed to update $H/.config/chezmoi/" "$OUT" "the error names the file"
assert_equals "" "$(calls chezmoi | grep '^apply')" "nothing is rendered"
rm "${WORK:?}/stubs/mv"
assert_rolled_back "unwritable state"

test_start "state_changed_during_the_apply_rolls_back"
fixture_reset
: >"$H/.config/starship.toml"
stub chezmoi <<'STUB'
[[ "$1" != managed ]] || printf '%s\n' "$HOME/.config/starship.toml"
[[ "$1 $2" != "apply --force" ]] ||
  printf '[data]\ntheme = "fix-light"\ntheme_mode = "auto"\n' | tee "$HOME/.config/chezmoi/"*.toml >/dev/null
STUB
ln -s "$(type -P tee)" "$WORK/stubs/tee"
ts_run -- fix-light
assert_contains "active theme state does not match the plan" "$OUT" "the read-back finds the difference"
assert_rolled_back "state mismatch"

test_start "a_full_apply_covers_every_managed_file"
fixture_reset
ts_run -- fix-light --full
assert_equals 0 "$RC" "the switch succeeds"
assert_contains "full apply completed" "$OUT" "the full apply is reported"
assert_contains $'apply --dry-run --force\napply --force\n' "$(calls chezmoi)"$'\n' "it is tried dry first, on everything"
assert_contains "$H/.config/extra.conf" "$(cat "$TXNS"/*/manifest.tsv)" "every managed file is in the snapshot"

test_start "a_failed_full_apply_restores_the_managed_files"
fixture_reset
printf 'mine\n' >"$H/.config/extra.conf"
stub chezmoi <<'STUB'
[[ "$1" != managed ]] || printf '%s\0' "$HOME/.config/extra.conf"
[[ "$1 $2" != "apply --force" ]] || { echo broken >"$HOME/.config/extra.conf"; exit 1; }
STUB
ts_run -- fix-light --full
assert_contains "required full apply failed" "$OUT" "the failure is reported"
assert_equals "mine" "$(cat "$H/.config/extra.conf")" "the half-applied file is restored"
assert_rolled_back "full apply failure"

test_start "a_full_apply_that_does_not_validate_never_runs"
fixture_reset
ts_run "FAKE_CHEZMOI_FAIL=apply --dry-run*" -- fix-light --full
assert_contains "full apply failed validation" "$OUT" "the failure is reported"
assert_not_contains "apply --force" "$(calls chezmoi)" "the real apply never runs"
assert_rolled_back "full validation failure"

test_start "a_macos_ghostty_config_that_cannot_be_written_rolls_back"
fixture_reset
GHOSTTY="$H/Library/Application Support/com.mitchellh.ghostty"
mkdir -p "$GHOSTTY" "$H/.config/ghostty"
printf 'new\n' >"$H/.config/ghostty/config"
stub cp <<STUB
[[ "\$1" == -p ]] || exit 1
exec "$(type -P cp)" "\$@"
STUB
ts_run FAKE_OS=Darwin -- fix-light
assert_contains "macOS app support config could not be updated" "$OUT" "the error names the file"
rm "${WORK:?}/stubs/cp"
assert_rolled_back "unwritable Ghostty config"

test_start "an_older_macos_ghostty_config_is_replaced"
printf 'old\n' >"$GHOSTTY/config"
ts_run FAKE_OS=Darwin -- fix-dark --force
assert_equals "0 new" "$RC $(cat "$GHOSTTY/config")" "Ghostty reads the new config"

test_start "a_current_macos_ghostty_config_is_left_alone"
printf 'new\n' >"$GHOSTTY/config"
ts_run FAKE_OS=Darwin -- fix-light
assert_equals 0 "$RC" "the switch succeeds"
assert_not_contains "mirrored config" "$OUT" "an identical copy is not written again"

# ---------------------------------------------------------------------------
# Applications that cannot be reloaded
# ---------------------------------------------------------------------------
test_start "ai_cli_adapter_results_are_reported"
fixture_reset
mkdir -p "$SRC/plugins/theme/libexec"
HELPER="$SRC/plugins/theme/libexec/sync-ai-cli-themes.py"
for row in 'print("not json")|provider result could not be parsed' \
  'raise SystemExit(1)|provider configs could not be updated' \
  'print("{\"providers\": []}")|no provider configs found' \
  'print("{\"providers\": [{\"provider\": \"codex\", \"status\": \"disabled\"}]}")|theme sync disabled for codex'; do
  printf '%s\n' "${row%|*}" >"$HELPER"
  ts_run -- fix-dark --force
  assert_equals "0 yes" "$RC $([[ "$OUT" == *"${row##*|}"* ]] && echo yes || echo no)" "the switch succeeds: ${row##*|}"
done

test_start "the_wallpaper_script_result_is_reported"
fixture_reset
mkdir -p "$SRC/plugins/theme/libexec"
for row in "Applied via swww|Wallpaper    applied" "no wallpaper for this theme|no custom wallpaper" \
  "unexpected|sync unavailable"; do
  printf 'echo "%s"\n' "${row%|*}" >"$SRC/plugins/theme/libexec/wallpaper-sync.sh"
  ts_run -- fix-dark --force
  assert_contains "${row#*|}" "$OUT" "'${row%|*}' means ${row#*|}"
done

test_start "applications_that_do_not_answer_are_skipped"
fixture_reset
stub tmux <<<'exit 0'
log_stub niri 1
mkdir -p "$H/.config/firefox" "$H/.mozilla/firefox/abc.default"
: >"$H/.config/firefox/user.js"
# No process has this number: it is above every system's limit.
ts_run DOT_THEME_SEQUENTIAL=1 "FAKE_PROCS=kitty 99999999
niri 99999999" -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds"
assert_contains "reload signal not delivered" "$OUT" "kitty"
assert_contains "config not found" "$OUT" "tmux without a config"
assert_contains "IPC unavailable" "$OUT" "niri"
assert_contains "link ~/.config/firefox/user.js into a profile" "$OUT" "a Firefox profile without the linked file"
assert_contains "kitty" "${OUT##*Skipped:}" "they are listed as skipped"

test_start "a_tmux_without_sessions_and_a_firefox_without_profiles"
fixture_reset
log_stub tmux 1
mkdir -p "$H/.config/firefox"
: >"$H/.config/firefox/user.js"
ts_run -- fix-light --force
assert_contains "no active sessions" "$OUT" "tmux is skipped"
assert_equals "list-sessions" "$(calls tmux)" "and not told to read a config"
assert_contains "light via Firefox content mode regenerated" "$OUT" "the Firefox preference is ready for a first profile"

test_start "firefox_profiles_are_found_on_macos"
PROFILE="$H/Library/Application Support/Firefox/Profiles/abc.default"
mkdir -p "$PROFILE"
: >"$PROFILE/user.js"
ts_run FAKE_OS=Darwin -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds"
assert_contains "Firefox content mode synced for 1 profile(s)" "$OUT" "the profile with the managed file is counted"

test_start "a_niri_config_that_cannot_be_replaced_is_kept"
fixture_reset
mkdir -p "$H/.config/niri" "$SRC/dot_config/niri"
echo "hand kept" >"$H/.config/niri/config.kdl"
: >"$SRC/dot_config/niri/config.kdl.tmpl"
stub mv <<STUB
[[ "\${!#}" != */niri/config.kdl ]] || exit 1
exec "$(type -P mv)" "\$@"
STUB
ts_run -- fix-light --force
assert_equals "0 fix-light fix light light" "$RC $(ts_active)" "the switch succeeds without it"
assert_contains "could not replace the current one" "$OUT" "the skip says why"
assert_equals "config.kdl hand kept" "$(ls -A "$H/.config/niri") $(cat "$H/.config/niri/config.kdl")" "the config stays, with no temporary file beside it"

test_start "a_neovim_server_that_refuses_is_reported"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$WORK/run/nvim.1.0"
log_stub nvim 1
ts_run -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds"
assert_contains "--server $WORK/run/nvim.1.0 --remote-expr" "$(calls nvim)" "the server was asked"
assert_contains "all 1 instance(s) failed" "$OUT" "and its refusal is reported"

test_start "only_neovim_servers_that_failed_are_counted_as_failed"
python3 -c 'import socket, sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$WORK/run/nvim.2.0"
stub nvim <<<'[[ "$2" == *nvim.1.0 ]]'
ts_run -- fix-dark --force
assert_contains "1 instance(s), 1 failed" "$OUT" "one of two"
stub nvim <<<':'
ts_run -- fix-dark --force
assert_equals 1 "$(printf '%s\n' "$OUT" | grep -c '2 instance(s)$')" "none of two: no failed count"

test_start "the_elapsed_time_works_without_nanoseconds"
fixture_reset
stub date <<STUB
[[ "\$*" != "+%s%N" ]] || { echo 1700000000N; exit 0; }
exec "$(type -P date)" "\$@"
STUB
ts_run -- fix-dark --force
assert_equals 0 "$RC" "the switch succeeds with the macOS date"
assert_equals 1 "$(printf '%s\n' "$OUT" | grep -cE 'Done in [0-9]*0ms')" "the summary counts whole seconds"

# A stand-in Ghostty: it logs the signals it gets. /proc tells the script
# which signals a process handles, so this path exists on Linux only.
start_ghostty() { # SIGNAL...
  rm -f "${WORK:?}/ghostty.ready" "${WORK:?}/ghostty.log"
  python3 - "$WORK" "$@" <<'PY' &
import signal, sys, time
work = sys.argv[1]
def got(number, _frame):
    with open(work + "/ghostty.log", "a") as log:
        log.write(signal.Signals(number).name + "\n")
for name in sys.argv[2:]:
    signal.signal(getattr(signal, name), got)
open(work + "/ghostty.ready", "w").close()
for _ in range(100):
    time.sleep(0.1)
PY
  APP_PID=$!
  local i
  for ((i = 0; i < 50; i++)); do
    [[ ! -e "$WORK/ghostty.ready" ]] || return 0
    sleep 0.1
  done
}
stop_ghostty() {
  kill "$APP_PID" 2>/dev/null
  wait "$APP_PID" 2>/dev/null
  APP_PID=""
}

# SIGUSR2 ends a process that has no handler for it. The second process
# handles the signal one number below, whose mask bit is the next one.
test_start "only_a_ghostty_that_handles_its_signal_gets_it"
if [[ -r /proc/self/status ]]; then
  fixture_reset
  start_ghostty SIGUSR2
  ts_run "FAKE_PROCS=ghostty $APP_PID" -- fix-dark --force
  for ((i = 0; i < 20; i++)); do [[ -s "$WORK/ghostty.log" ]] || sleep 0.05; done
  assert_equals "SIGUSR2" "$(cat "$WORK/ghostty.log" 2>/dev/null)" "the process gets the reload signal once"
  assert_contains "SIGUSR2 → PID $APP_PID" "$OUT" "and the reload is reported"
  stop_ghostty
  for handled in "" SIGSEGV; do
    # shellcheck disable=SC2086 # empty: no signal at all
    start_ghostty $handled
    ts_run "FAKE_PROCS=ghostty $APP_PID" -- fix-dark --force
    sleep 0.2
    assert_true "kill -0 $APP_PID 2>/dev/null" "handling '${handled:-nothing}': it still runs"
    assert_file_not_exists "$WORK/ghostty.log" "and got no signal"
    assert_contains "no runtime reload target was found" "$OUT" "the skip is reported"
    stop_ghostty
  done
else
  test_skip "not Linux"
fi

ts_results
