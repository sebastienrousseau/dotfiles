#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2154
# The commands of somebody who upgraded: the dotfiles are installed by mise and
# the checkout of an old release is still in ~/.dotfiles. Every other test runs
# on a fresh home or in this checkout, and passed while these failed.
# The home and its stand-ins: tests/framework/upgraded_home.sh.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../framework/assertions.sh"
source "$SCRIPT_DIR/../framework/upgraded_home.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-upgraded.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# home NAME: an upgraded home of its own for the tests that follow.
home() { mkdir -p "$WORK/$1" && upgraded_home "$WORK/$1"; }

# run [NAME=value...] COMMAND...: on that home; its output in OUT, status in RC.
run() {
  RC=0
  OUT="$(on_home "$@" 2>&1)" || RC=$?
}
lacks() { assert_false "[[ \"\$2\" == *\"\$1\"* ]]" "$3"; }

# ── dot system update ───────────────────────────────────────────────────
home update
test_start "an_update_that_fails_keeps_the_dot_that_runs"
run FAIL_APPLY=1 dot system update
assert_equals 1 "$RC" "the update fails"
assert_contains "changed since chezmoi last wrote it" "$OUT" "and says why"
run dot --version
assert_equals "dot 9.9.1" "$OUT" "dot still works"

test_start "the_command_it_recommends_finishes_the_update"
run dot config update
assert_equals 0 "$RC" "dot config update works without a git checkout"
run dot --version
assert_equals "dot 9.9.2" "$OUT" "and the new release runs"

test_start "the_next_update_removes_the_old_release"
run dot system update
assert_equals 0 "$RC" "nothing fails"
assert_equals "9.9.2" "$(ls "$TREES")" "one release is left"

test_start "a_tool_that_did_not_install_is_a_failure_with_its_name"
run FAIL_INSTALL=hyperfine MISSING="hyperfine" dot system update
assert_equals 1 "$RC" "not a green tick"
assert_contains "Not installed: hyperfine" "$OUT" "the tool is named"

test_start "a_checkout_is_not_changed_by_its_own_update"
printf '#!/bin/sh\necho "nix $*" >>"$CALLS"\n[ "$1" != flake ] || echo changed >>flake.lock\n' | tee "$WORK/update/bin/nix" >"$WORK/update/bin/nix-collect-garbage"
chmod +x "$WORK/update/bin/"nix*
mkdir -p "$TREES/9.9.2/nix" && : >"$TREES/9.9.2/nix/flake.nix"
run dot system update
lacks "nix" "$(cat "$CALLS")" "no lock file changes and no generation is deleted"

# ── dot ai update ───────────────────────────────────────────────────────
home pins
test_start "one_tool_is_updated_and_no_other_pin_moves"
printf '#!/bin/sh\necho crush\n' >"$H/.local/bin/crush"
chmod +x "$H/.local/bin/crush"
before="$(cat "$H/.config/mise/conf.d/00-dotfiles.toml")"
run dot ai update crush
assert_equals "$before" "$(cat "$H/.config/mise/conf.d/00-dotfiles.toml")" "the old checkout's pins stay out"
assert_equals "" "$(git -C "$H/.dotfiles" status --porcelain)" "and it is not edited"
assert_contains "updated: 1.0.0 -> 1.99.0" "$OUT" "the newer release is named"

# ── dot doctor restore ──────────────────────────────────────────────────
test_start "restoring_an_older_release_leaves_the_old_checkout_alone"
echo "my own line" >>"$H/.dotfiles/README.md"
run dot doctor restore --git HEAD~1
assert_equals 1 "$RC" "refused"
assert_contains "installed by mise" "$OUT" "it says why"
assert_file_contains "$H/.dotfiles/README.md" "my own line" "the edit is still there"

# ── reports that read the dotfiles ──────────────────────────────────────
home reports
# reports NAME: the same answers with the old checkout there and without it.
reports() {
  run dot shell alias list
  assert_contains "dotdoc" "$OUT" "$1: the aliases are listed"
  run dot doctor conflict list
  assert_contains "Alias & Command Conflicts" "$OUT" "$1: so are the conflicts"
  run dot tool list --locked
  assert_contains "$pinned" "$OUT" "$1: the pins are read"
  lacks "20.0.0" "$OUT" "$1: and are not the old ones"
  run dot doctor status
  lacks "Not found" "$(grep "source directory" <<<"$OUT")" "$1: the source folder is found"
  lacks "Not a git repo" "$OUT" "$1: a release is not blamed for having no git history"
}
pinned="$(sed -n 's/^"\{0,1\}node"\{0,1\} = "\([^"]*\)".*/\1/p' "$TREES/9.9.1/defaults/dot_config/mise/conf.d/00-dotfiles.toml")"
test_start "reports_read_the_release_that_is_applied"
reports "beside an old checkout"
# With what that home finds: on a Mac, zstd is in Homebrew's folder.
if on_home sh -c "command -v zstd" >/dev/null 2>&1 && tar --zstd --version >/dev/null 2>&1; then
  run dot config export "$WORK/export"
  assert_contains "cd $TREES/9.9.1 && ./install.sh --force" "$OUT" "an export is restored with its own installer"
  lacks "Adding: $H/.dotfiles" "$OUT" "and does not carry the old checkout"
fi
mv "$H/.dotfiles" "$H/elsewhere"
reports "without one"

test_start "a_secret_in_the_release_that_is_applied_is_found"
run dot security score show
before="$OUT"
printf 'api_%s="%s"\n' key not-a-real-one >"$TREES/9.9.1/defaults/leak.sh"
run dot security score show
assert_not_equals "$(grep "hardcoded" <<<"$before")" "$(grep "hardcoded" <<<"$OUT")" "it costs points"
rm -f "$TREES/9.9.1/defaults/leak.sh"
run dot mcp check
lacks "command not found" "$OUT" "and dot mcp check runs to its end"

test_start "the_tools_beside_dot_find_the_release_too"
run bash "$TREES/9.9.1/defaults/dot_local/bin/executable_dot-ai"
assert_contains "Usage: dot ai ask" "$OUT" "dot-ai starts"
if command -v python3 >/dev/null 2>&1; then
  run python3 "$TREES/9.9.1/scripts/tools/detect-collisions.py"
  assert_contains "$TREES/9.9.1/defaults/.chezmoitemplates" "$OUT" "detect-collisions.py scans the release"
  run DOTFILES_DIR="$H/gone" python3 "$TREES/9.9.1/scripts/tools/detect-collisions.py"
  assert_equals 1 "$RC" "a folder that is not there is not a clean result"
fi

# ── a session from before the update ────────────────────────────────────
# start SHELL FILE VALUE: DOTFILES_DIR after SHELL read our FILE, of release
# 9.9.2, in a session that had VALUE.
start() {
  sed -e "s#{{ template \"dotfiles-dir\" . }}#\"\$HOME\"'${TREES#"$H"}/9.9.2'#" -e '/^{{/d' \
    "$TREES/9.9.1/defaults/dot_config/$2" | sed -nE '/^(case|if).*DOTFILES_DIR/,/^(esac|end)$/p' >"$H/start"
  on_home DOTFILES_DIR="$3" "$(command -v "$1")" -c '. "$HOME/start"; echo "$DOTFILES_DIR"'
}
home session
test_start "a_session_from_before_the_update_reads_the_new_release"
mkdir -p "$H/src/dotfiles"
for shell in bash zsh fish; do
  command -v "$shell" >/dev/null 2>&1 || continue
  file=shell/00-core-paths.sh.tmpl
  [[ "$shell" != fish ]] || file=fish/conf.d/env.fish.tmpl
  assert_equals "$TREES/9.9.2" "$(start "$shell" "$file" "")" "$shell: a new login"
  assert_equals "$TREES/9.9.2" "$(start "$shell" "$file" "$TREES/9.9.1")" "$shell: in a tmux of the last release"
  assert_equals "$TREES/9.9.2" "$(start "$shell" "$file" "$H/gone")" "$shell: a folder that is gone"
  assert_equals "$H/src/dotfiles" "$(start "$shell" "$file" "$H/src/dotfiles")" "$shell: your own checkout stays"
done

# ── jobs that run while nobody looks ────────────────────────────────────
home jobs
mac() { run DOT_SYSTEM_OS=Darwin DOT_LAUNCHD_INTERVAL=0 "$@"; }
plist="$H/Library/LaunchAgents/com.sebastienrousseau.dot-maintenance.plist"
program() { awk -F'[<>]' '/<string>\// { print $3; exit }' "$plist"; }

test_start "a_maintenance_job_outlives_the_release_that_made_it"
mac FAIL_BOOTSTRAP=2 dot system schedule set weekly
assert_equals 0 "$RC" "launchd that refuses for a moment is asked again"
run dot system update
run dot system update
assert_equals "9.9.2" "$(ls "$TREES")" "the release that made the job is gone"
run "$(program)" --version
assert_equals "dot 9.9.2" "$OUT" "the job runs the new one"

test_start "a_job_of_an_older_release_is_repaired_by_the_apply"
sed -i.old "s#<string>/.*/dot</string>#<string>$TREES/9.9.1/bin/dot</string>#" "$plist"
mac dot doctor
assert_contains "its program is gone (~/.local/share/mise/installs/github-sebastienrousseau-dotfiles/9.9.1/bin/dot)" \
  "$OUT" "until then dot doctor says what is wrong"
assert_contains "Repair: dot system schedule set weekly" "$OUT" "and what repairs it"
uh_script run_onchange_after_40-maintenance-job.sh plugins/system/libexec/system/schedule.sh >"$WORK/repair.sh"
mac bash "$WORK/repair.sh"
assert_equals "$H/.local/bin/dot" "$(program)" "the job is pointed at the dot that stays"
mac dot doctor
lacks "dot-maintenance" "$OUT" "and dot doctor is quiet again"

test_start "a_job_that_launchd_refuses_says_how_to_start_it"
rm -f "$WORK/jobs/launchd/.fail"
mac FAIL_BOOTSTRAP=99 dot system schedule set daily
assert_equals 1 "$RC" "it fails"
assert_contains "To start it now: launchctl bootstrap gui/$(id -u) \"$plist\"" "$OUT" "with the command"
mac dot doctor
assert_contains "not running. Start it: dot system schedule set daily" "$OUT" "and dot doctor repeats it"

test_start "an_update_that_failed_in_the_background_is_reported"
run FAIL_APPLY=1 dot config update --async
for ((i = 0; i < 100; i++)); do
  [[ ! -s "$H/.local/state/dot/config/update/last.status" ]] || break
  sleep 0.1
done
run dot doctor
assert_contains "the last one failed (exit 1); the log: ~/.local/state/dot/config/update/last.log" "$OUT" "with its log"
run dot config update
run dot doctor
lacks "the last one failed" "$OUT" "until one succeeds"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
