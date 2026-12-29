#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# run_provision (install/lib/provision.sh) against stub provisioning
# scripts: it runs only scripts whose content changed since their last
# successful run (or every script with --all), records each script's exit
# status, and fails at the end naming every script that failed.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

WORK="$(mktemp -d -t dot-provision.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

SRC="$WORK/src"
PROV="$SRC/install/provision"
RUNS="$WORK/runs"
export XDG_STATE_HOME="$WORK/state"
STATE="$XDG_STATE_HOME/dot/provision"
mkdir -p "$PROV" "$WORK/bin"

# A chezmoi stub whose execute-template renders by substituting {{ .x }}.
printf '#!/usr/bin/env bash\n[[ "$1" == execute-template ]] || exit 2\nsed "s/{{ .x }}/rendered/"\n' >"$WORK/bin/chezmoi"
chmod +x "$WORK/bin/chezmoi"
export PATH="$WORK/bin:$PATH"

# script <file> <body>: a provisioning script that logs its name to $RUNS,
# then runs <body>.
script() {
  printf '#!/usr/bin/env bash\necho "%s" >>"%s"\n%s\n' "${1%%.*}" "$RUNS" "$2" >"$PROV/$1"
}

# provision [args]: run_provision in a subshell; output in $OUT, rc in $RC.
provision() {
  : >"$RUNS"
  SECONDS=0
  OUT="$(source "$REPO_ROOT/install/lib/provision.sh" && run_provision "$SRC" "$@" 2>&1 </dev/null)"
  RC=$?
}

ran() { grep -qx "$1" "$RUNS"; }

script run_onchange_10-ok.sh 'exit 0'
script run_onchange_20-fails.sh 'exit 3'
script run_onchange_30-changes.sh 'exit 0'
script run_once_install_shell.sh 'exit 0'

test_start "first_run_runs_every_script_and_fails_on_a_failure"
provision
assert_not_equals "0" "$RC" "a failing script makes run_provision fail"
assert_true 'ran run_onchange_10-ok' "the passing script ran"
assert_true 'ran run_onchange_20-fails' "the failing script ran"
assert_true 'ran run_onchange_30-changes' "the script after the failure still ran"
# The shell scripts make zsh/fish the login shell, which needs the shell
# installed: by the package scripts, so they come after every run_onchange_.
assert_equals "run_once_install_shell" "$(tail -n 1 "$RUNS")" "run_once_install_* scripts run last"
assert_contains "run_onchange_20-fails.sh" "$OUT" "the failed script is named"
assert_contains "exit 3" "$OUT" "with its exit status"
assert_file_contains "$STATE/status" "run_onchange_20-fails.sh 3" "the failure's exit status is recorded"
assert_file_contains "$STATE/status" "run_onchange_10-ok.sh 0" "a success's exit status is recorded"

test_start "unchanged_scripts_are_skipped_and_failures_retried"
provision
assert_not_equals "0" "$RC" "the still-failing script fails the run again"
assert_false 'ran run_onchange_10-ok' "an unchanged script that passed is skipped"
assert_true 'ran run_onchange_20-fails' "a script that failed last time runs again"
assert_file_contains "$STATE/status" "run_onchange_10-ok.sh skipped" "a skip is recorded"

test_start "a_changed_script_runs_again"
script run_onchange_20-fails.sh 'exit 0'
script run_onchange_30-changes.sh 'echo v2 >/dev/null'
provision
assert_equals "0" "$RC" "every script passes"
assert_true 'ran run_onchange_30-changes' "the changed script ran"
assert_false 'ran run_onchange_10-ok' "the unchanged script did not"
provision
assert_equals "" "$(cat "$RUNS")" "nothing runs when nothing changed"
assert_equals "0" "$RC" "and the run succeeds"

test_start "all_runs_every_script"
provision --all
assert_equals "0" "$RC" "--all succeeds"
assert_true 'ran run_onchange_10-ok' "--all runs an unchanged script"
assert_true 'ran run_onchange_30-changes' "and every other one"

test_start "a_template_runs_rendered_and_reruns_when_its_rendering_changes"
printf '#!/usr/bin/env bash\necho "{{ .x }}" >>"%s"\n' "$RUNS" >"$PROV/run_onchange_40-tmpl.sh.tmpl"
provision
assert_equals "rendered" "$(cat "$RUNS")" "the rendered template ran"
provision
assert_equals "" "$(cat "$RUNS")" "an unchanged template is skipped"
printf '#!/usr/bin/env bash\nsed "s/{{ .x }}/other/"\n' >"$WORK/bin/chezmoi"
provision
assert_equals "other" "$(cat "$RUNS")" "a template whose rendering changed runs again"

test_start "a_template_that_fails_to_render_is_a_failure"
printf '#!/usr/bin/env bash\nexit 1\n' >"$WORK/bin/chezmoi"
provision --all
assert_not_equals "0" "$RC" "a render failure fails the run"
assert_contains "run_onchange_40-tmpl.sh.tmpl could not be rendered" "$OUT" "says the template did not render"
assert_contains "run_onchange_40-tmpl.sh.tmpl (exit 1)" "$OUT" "and names it among the failures"
assert_file_contains "$STATE/status" "run_onchange_40-tmpl.sh.tmpl 1" "a render failure is recorded as exit 1"

# Scripts beside each other: started together, reported in order. The barrier
# scripts pass only when both run at once: each waits for the other's mark.
rm -f "$PROV"/run_on* "$STATE/hashes"
FAKE_OS=Linux
printf '#!/bin/sh\n[ "$1" = -s ] && echo "$FAKE_OS" && exit\nexec /usr/bin/uname "$@"\n' >"$WORK/bin/uname"
chmod +x "$WORK/bin/uname"
export FAKE_OS
# A Linux without libatomic, which mise's node links: the packages come first.
export _PROVISION_ROOT="$WORK/root"
# meet <mine> <other>: succeeds once <other> has made its mark too (10 s).
meet() {
  printf 'touch "%s/mark-%s"; i=0; until [ -e "%s/mark-%s" ]; do i=$((i + 1)); [ $i -lt 100 ] || exit 9; sleep 0.1; done; echo "out %s"' \
    "$WORK" "$1" "$WORK" "$2" "$1"
}
script run_onchange_10-linux-packages.sh "[ ! -e '$WORK/mark-25' ] || exit 8"
script run_onchange_15-ai.sh "$(meet 15 26)"
script run_onchange_25-python.sh "touch '$WORK/mark-25'"
script run_onchange_26-rust.sh "$(meet 26 15)"
script run_onchange_27-go.sh 'echo "go broke"; exit 4'
script run_onchange_30-last.sh "[ -e '$WORK/mark-26' ]"

test_start "independent_scripts_run_at_the_same_time"
provision
assert_file_contains "$STATE/status" "run_onchange_10-linux-packages.sh 0" "the packages had Linux to themselves"
assert_file_contains "$STATE/status" "run_onchange_15-ai.sh 0" "the AI tools met the Rust tools"
assert_file_contains "$STATE/status" "run_onchange_26-rust.sh 0" "and the other way round"
assert_file_contains "$STATE/status" "run_onchange_30-last.sh 0" "a later script waits for them"

test_start "a_background_failure_is_shown_and_fails_the_run"
assert_not_equals "0" "$RC" "the run fails"
assert_contains "go broke" "$OUT" "with the script's own output"
assert_contains "run_onchange_27-go.sh (exit 4)" "$OUT" "and its name and status"

test_start "background_output_stays_in_order"
assert_equals "15-ai 25-python 26-rust 27-go 30-last" \
  "$(sed -n 's/.*← run_onchange_\(..-[a-z]*\).sh (rc.*/\1/p' <<<"$OUT" | tr '\n' ' ' | sed 's/ $//')" \
  "each script is reported once, in its place"

test_start "every_background_success_is_recorded"
provision
assert_equals "run_onchange_27-go" "$(cat "$RUNS")" "only the failed one runs again"

test_start "linux_runs_everything_beside_its_packages_when_it_can"
rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
mkdir -p "$WORK/root/usr/lib/x86_64-linux-gnu" && touch "$WORK/root/usr/lib/x86_64-linux-gnu/libatomic.so.1"
script run_onchange_10-linux-packages.sh "$(meet 10 15)"
script run_onchange_15-ai.sh "$(meet 15 26)"
script run_onchange_26-rust.sh "$(meet 26 10)"
provision
assert_equals "0" "$RC" "the packages, the AI and the Rust tools all met: $OUT"

# With libatomic but no curl or no unzip, the tools beside the packages
# could not be downloaded or unpacked.
host_path="$PATH"
for tool in curl unzip; do
  test_start "linux_without_${tool}_installs_its_packages_first"
  rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
  script run_onchange_10-linux-packages.sh "sleep 0.5; [ ! -e '$WORK/mark-26' ] || exit 8; touch '$WORK/mark-10'"
  script run_onchange_26-rust.sh "[ -e '$WORK/mark-10' ] && touch '$WORK/mark-26'"
  PATH="$WORK/bin:$(host_path_without "$WORK/no-$tool" "$tool")"
  provision
  PATH="$host_path"
  assert_equals "0" "$RC" "the packages had Linux to themselves: $OUT"
  assert_file_exists "$WORK/mark-26" "and the Rust tools came after them"
done

test_start "macos_runs_everything_else_beside_homebrew"
rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
FAKE_OS=Darwin
script run_onchange_05-runtimes.sh "[ ! -e '$WORK/mark-15' ] && touch '$WORK/runtimes'"
script run_onchange_10-darwin-packages.sh "$(meet 10 15)"
script run_onchange_15-ai.sh "[ -e '$WORK/runtimes' ] || exit 7; $(meet 15 25)"
script run_onchange_25-python.sh "[ -e '$WORK/runtimes' ] || exit 7; $(meet 25 27)"
script run_onchange_27-go.sh "[ -e '$WORK/runtimes' ] || exit 7; $(meet 27 10)"
provision
assert_equals "0" "$RC" "after the runtimes, Homebrew, the AI, Python and Go tools all met: $OUT"

# DOTFILES_PROVISION_BESIDE exists for as long as the script in front runs.
test_start "a_background_script_can_wait_for_the_one_in_front"
rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
script run_onchange_10-darwin-packages.sh "$(meet 10 26); sleep 0.3; touch '$WORK/mark-homebrew'; exit 5"
script run_onchange_26-rust.sh "[ -e \"\$DOTFILES_PROVISION_BESIDE\" ] || exit 6
$(meet 26 10)
while [ -e \"\$DOTFILES_PROVISION_BESIDE\" ]; do sleep 0.1; done
[ -e '$WORK/mark-homebrew' ]"
provision
assert_file_contains "$STATE/status" "run_onchange_26-rust.sh 0" "it goes on when the other is done, even if that failed"

test_start "an_interrupt_stops_the_background_scripts"
rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
FAKE_OS=Linux
script run_onchange_15-ai.sh "touch '$WORK/mark-15'; sleep 30"
script run_onchange_26-rust.sh "echo \$\$ >'$WORK/bgpid'; sleep 31"
(source "$REPO_ROOT/install/lib/provision.sh" && run_provision "$SRC" >/dev/null 2>&1 </dev/null) &
runner=$!
for _ in {1..100}; do [[ -s "$WORK/bgpid" && -e "$WORK/mark-15" ]] && break || sleep 0.1; done
pkill -P "$runner" -f run_onchange_15 2>/dev/null
kill -TERM "$runner"
wait "$runner"
assert_equals "130" "$?" "the run ends as interrupted"
sleep 0.2
assert_false "kill -0 '$(cat "$WORK/bgpid")' 2>/dev/null" "the background script is gone"

# Two scripts can finish at the same moment: the one that finds the hash file
# locked waits for the lock and then records its success.
test_start "a_success_is_recorded_after_another_one"
rm -f "$PROV"/run_on* "$STATE/hashes" "$WORK"/mark-*
script run_onchange_10-ok.sh "mkdir '$STATE/hashes.lock'
(sleep 0.3 && echo 'other 123' >>'$STATE/hashes' && rmdir '$STATE/hashes.lock') >/dev/null 2>&1 &"
provision
assert_equals "0" "$RC" "the run succeeds"
assert_equals "other run_onchange_10-ok.sh" "$(awk '{print $1}' "$STATE/hashes" | paste -sd' ' -)" "and keeps both entries"
assert_dir_not_exists "$STATE/hashes.lock" "the lock is free again"

test_start "a_mac_without_sha256sum"
rm -f "$PROV"/run_on* "$STATE/hashes"
script run_onchange_10-ok.sh 'exit 0'
mkdir -p "$WORK/shabin"
printf '#!/bin/sh\n[ "$1 $2" = "-a 256" ] && cat >/dev/null && echo "from-shasum  -"\n' >"$WORK/shabin/shasum"
chmod +x "$WORK/shabin/shasum"
host_path="$PATH"
PATH="$WORK/shabin:$(path_without "$WORK/nosha" sha256sum shasum)"
provision
PATH="$host_path"
assert_equals "0" "$RC" "the run succeeds"
assert_equals "run_onchange_10-ok.sh from-shasum" "$(cat "$STATE/hashes")" "shasum gives the hash"

test_start "no_provision_directory_is_a_no_op"
OUT="$(source "$REPO_ROOT/install/lib/provision.sh" && run_provision "$WORK/empty" 2>&1)"
assert_equals "0" "$?" "a source without install/provision succeeds"

test_summary
