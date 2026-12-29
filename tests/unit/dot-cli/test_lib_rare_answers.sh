#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Functions of lib/dot when what they ask gives no answer, or an odd one. The
# programs they ask (herdr-core, tmux, mise, chezmoi) are stand-ins.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── agents in a terminal ─────────────────────────────────────────────────────
test_start "a_runtime_that_says_nothing_is_not_one_without_terminals"
with_lib lib/dot/agent-runtime.sh '_dot_rt_hc() { :; }; rc=0; dot_rt_live hc || rc=$?; echo "$rc"
  _dot_rt_hc() { echo "{\"terminals\": []}"; }; rc=0; dot_rt_live hc || rc=$?; echo "$rc"'
assert_equals "0|1
0" "$RC|$OUT" "an empty list is an answer"

test_start "a_text_without_a_pane_to_go_to_is_not_sent"
with_lib lib/dot/agent-runtime.sh '_dot_rt_tmux() { [[ "$1" == list-panes ]] || echo "tmux $1"; }; rc=0; dot_rt_send tmux gone hello || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "tmux would type it where you are"

# ── a name with a slip in it ─────────────────────────────────────────────────
test_start "a_word_is_taken_for_a_name_only_when_it_is_close_to_one"
with_lib lib/dot/ai-roster.sh 'for word in codex claud clause cladue amb claudexxx xyzzy cla; do
  rc=0; near="$(ai_nearest "$word" "claude codex amp")" || rc=$?; echo "$word $rc ${near:--}"; done'
assert_equals "0|codex 0 codex
claud 0 claude
clause 0 claude
cladue 0 claude
amb 0 amp
claudexxx 1 -
xyzzy 1 -
cla 1 -" "$RC|$OUT" "a letter off, or two in a longer word"

# ── the last update, for dot doctor ──────────────────────────────────────────
test_start "the_last_update_is_a_warning_only_when_it_failed"
update='_job_warn() { echo "$2"; }; pretty_path() { echo "$1"; }; last="$XDG_STATE_HOME/dot/config/update"; mkdir -p "$last"; '
with_lib lib/dot/doctor-jobs.sh "$update"'_doctor_job_update; for code in 0 "" x3 3x; do echo "$code" >"$last/last.status"; _doctor_job_update; done'
assert_equals "0|" "$RC|$OUT" "not without a record, nor with one that is no status"
with_lib lib/dot/doctor-jobs.sh "$update"'echo 3 >"$last/last.status"; _doctor_job_update; echo x >"$last/last.log"; _doctor_job_update'
assert_equals "0|the last one failed (exit 3). Try again: dot config update
the last one failed (exit 3); the log: $H/state/dot/config/update/last.log. Try again: dot config update" "$RC|$OUT" "and the log is named when there is one"

# ── a source that mise installed ─────────────────────────────────────────────
test_start "the_release_the_launcher_starts_is_kept_when_mise_would_drop_it"
# unpinned SAYS: what mise prints when asked which releases it would remove.
unpinned() {
  with_lib lib/dot/mise-source.sh 'mkdir -p .local/bin; echo "exec /x/installs/github-sebastienrousseau-dotfiles/1.2.3/bin/dot" >.local/bin/dot
    mise() { '"$1"'; }; rc=0; dot_mise_launcher_unpinned || rc=$?; echo "$rc"'
}
unpinned 'echo "$DOT_MISE_SOURCE_TOOL 1.2.3"'
assert_equals "0|1.2.3
0" "$RC|$OUT" "it is named"
unpinned 'echo "$DOT_MISE_SOURCE_TOOL 1.2.2"; echo "other 1.2.3"'
assert_equals "0|1" "$RC|$OUT" "another one, or another tool of that version, is not"
unpinned 'return 1'
assert_equals "0|2" "$RC|$OUT" "and a mise that does not answer has a status of its own"

test_start "an_apply_that_fails_is_a_failure_with_its_reason"
with_lib lib/dot/externals.sh 'chezmoi() { [[ "$1" == apply ]] || echo "chezmoi: Get \"https://x.invalid/f\": no route" >&2; return 3; }
  rc=0; dot_chezmoi_apply || rc=$?; echo "$rc"'
assert_contains "could not be downloaded: https://x.invalid/f" "$OUT" "it names the download that stopped it"
assert_equals "0|3" "$RC|$(tail -n 1 <<<"$OUT")" "and keeps the status of the apply"

print_summary
