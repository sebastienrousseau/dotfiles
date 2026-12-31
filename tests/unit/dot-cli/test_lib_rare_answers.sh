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
with_lib plugins/doctor/libexec/diagnose/jobs.sh "$update"'_doctor_job_update; for code in 0 "" x3 3x; do echo "$code" >"$last/last.status"; _doctor_job_update; done'
assert_equals "0|" "$RC|$OUT" "not without a record, nor with one that is no status"
with_lib plugins/doctor/libexec/diagnose/jobs.sh "$update"'echo 3 >"$last/last.status"; _doctor_job_update; echo x >"$last/last.log"; _doctor_job_update'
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

test_start "the_missing_tools_are_named_up_to_five"
with_lib lib/dot/preflight.sh 'mise() { [[ "$PWD" == "$HOME" ]] || return 1; printf "%s 1.0\n" a b b c ${more:-}; }; mkdir project; cd project
  dot_mise_missing; more="d e f g" dot_mise_missing; mise() { :; }; dot_mise_missing'
assert_equals "0|a, b, c
a, b, c, d, e and 2 more" "$RC|$OUT" "as the home pins them, and nothing when none is"

test_start "an_apply_that_fails_is_a_failure_with_its_reason"
with_lib lib/dot/externals.sh 'chezmoi() { [[ "$1" == apply ]] || echo "chezmoi: Get \"https://x.invalid/f\": no route" >&2; return 3; }
  rc=0; dot_chezmoi_apply || rc=$?; echo "$rc"'
assert_contains "could not be downloaded: https://x.invalid/f" "$OUT" "it names the download that stopped it"
assert_equals "0|3" "$RC|$(tail -n 1 <<<"$OUT")" "and keeps the status of the apply"

# ── where dot is ─────────────────────────────────────────────────────────────
test_start "only_a_full_path_without_detours_is_plain"
with_lib lib/dot/sdk.sh 'for path in /a/b / a/b /a//b /a/./b /a/../b /a/.. /a/.b; do ! _dot_is_plain_path "$path" || echo "$path"; done'
assert_equals "0|/a/b
/a/.b" "$RC|$OUT" "the others are looked up"

test_start "a_link_anywhere_above_a_path_is_seen"
with_lib lib/dot/sdk.sh 'mkdir -p real/a; ln -s real link; for path in real/a link/a link; do ! _dot_has_link "$HOME/$path" || echo "$path"; done'
assert_equals "0|link/a
link" "$RC|$OUT" "and only there"

test_start "a_source_without_a_version_file_is_no_error"
with_lib lib/dot/sdk.sh '_dot_find_source() { REPLY="$HOME"; }; DOTFILES_VERSION=1.2.3 dotfiles_version
  printf "{\n  \"version\": \"4.5.6\"\n}\n" >package.json; dotfiles_version'
assert_equals "0|1.2.3
4.5.6" "$RC|$OUT" "the environment says it then"

test_start "no_source_is_said_with_where_it_was_looked_for"
with_lib lib/dot/source-tree.sh 'dot_source_tree() { [[ "$1" == here ]] && echo /src; }
  dot_source_tree_or_say here; rc=0; dot_source_tree_or_say gone 2>&1 || rc=$?; echo "$rc"'
assert_equals "0|/src
No dotfiles source was found (DOTFILES_DIR, ~/.dotfiles, ~/.local/share/chezmoi). See: chezmoi source-path
1" "$RC|$OUT" "and the one that is there is just named"

test_start "a_launcher_that_works_is_left_alone"
launcher='mkdir -p .local/bin co/bin; : >co/bin/dot; chmod +x co/bin/dot; dot_chezmoi_tree() { echo "$HOME/co"; }
  start() { echo "exec \"$1/defaults/../bin/dot\" \"\$@\"" >.local/bin/dot; }; keep() { rc=0; dot_launcher_keep_running || rc=$?; echo "$rc"; }; '
with_lib lib/dot/source-tree.sh "$launcher"'keep; start "$HOME/co"; keep'
assert_equals "0|1
1" "$RC|$OUT" "and so is one that is not there"
with_lib lib/dot/source-tree.sh "$launcher"'start /gone; dot_chezmoi_tree() { return 1; }; keep; cat .local/bin/dot'
assert_equals '0|1
exec "/gone/defaults/../bin/dot" "$@"' "$RC|$OUT" "and one that no source can take over"
with_lib lib/dot/source-tree.sh "$launcher"'start /gone; keep; cat .local/bin/dot'
assert_equals "0|/gone
0
exec \"$H/co/defaults/../bin/dot\" \"\$@\"" "$RC|$OUT" "one that names a release that is gone starts the source"

test_start "a_file_that_cannot_take_the_old_ones_place_is_a_failure"
with_lib lib/dot/whole-file.sh 'echo old >f; mv() { return 1; }; rc=0; dot_write_whole --replace f echo new || rc=$?; echo "$rc"; cat f; ls -A'
assert_equals "0|1
old
f" "$RC|$OUT" "the old one stays, and nothing beside it"

test_start "help_points_to_a_domains_own_help_only_where_there_is_one"
with_lib lib/dot/help.sh '_dot_record() { _REC="$also|x"; }; also="toggle next help"; _dot_help_entry_words theme; also="toggle next"; _dot_help_entry_words theme'
assert_equals "0|
  Also: dot theme toggle, next
  'dot theme help' says what each does.

  Also: dot theme toggle, next" "$RC|$OUT" "after the words it runs"

test_start "a_secret_on_a_command_line_is_masked_by_its_name"
with_lib lib/dot/log.sh 'dot_masked run --password=a --api-key b --token -v c GITHUB_TOKEN=d "Authorization: Bearer e" --auth f; printf "%s\n" "${MASKED[*]}"
  dot_masked --max-tokens 5 --author g --newpwd=h token i pwdx=j --name=k; printf "%s\n" "${MASKED[*]}"'
assert_equals "0|run --password=*** --api-key *** --token -v c GITHUB_TOKEN=*** Authorization: *** --auth ***
--max-tokens 5 --author g --newpwd=h token i pwdx=j --name=k" "$RC|$OUT" "and a word with another name is left as it is"

test_start "a_helper_that_did_not_compile_has_no_path"
helper='mkdir -p source/tui; unset CARGO_HOME; cargo() { echo "in ${PWD##*/}, $DOT_VERSION"; return "$fails"; }; '
for fails in 0 1; do
  with_lib lib/dot/install-go-helper.sh "fails=$fails; $helper"'rc=0; dot_compile_rust_helper source/tui 1.2.3 2>log || rc=$?; echo "$rc"; cat log'
  case "$fails" in
    0) assert_equals "0|$H/.cache/dot/rust/tui/release/tui
0
in tui, 1.2.3" "$RC|$OUT" "one that did has it in the cache" ;;
    1) assert_equals "0|1
in tui, 1.2.3" "$RC|$OUT" "but a status" ;;
  esac
done
with_lib lib/dot/install-go-helper.sh 'cargo() { echo built; }; rc=0; dot_compile_rust_helper gone 1.2.3 2>/dev/null || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "nor has one without a source"

test_start "a_menu_is_drawn_only_for_who_did_not_ask_for_plain_words"
with_lib lib/dot/ui-ask.sh 'gum() { :; }; unset DOTFILES_NO_TUI DOTFILES_ACCESSIBILITY; ask() { if ui_gum_menu_ok; then echo menu; else echo words; fi; }
  ask; DOTFILES_NO_TUI=1 ask; DOTFILES_ACCESSIBILITY=1 ask; command() { return 1; }; ask'
assert_equals "0|menu
words
words
words" "$RC|$OUT" "and only with gum"

test_start "the_themes_are_merged_again_only_after_a_change"
with_lib plugins/theme/libexec/sync/catalog.sh 'dot_theme_own_file() { echo own.toml; };
  echo a >own.toml; echo b >shipped.toml; exec 3>&2; _dot_theme_merge() { echo merge >&3; echo "$3"; }
  for change in "" "" own.toml "" shipped.toml ""; do [[ -z "$change" ]] || echo c >>"$change"; dot_theme_catalog shipped.toml >/dev/null; echo done; done'
assert_equals "0|merge
done
done
merge
done
done
merge
done
done" "$RC|$OUT" "of either file"

test_start "a_spinner_turns_until_the_work_ends"
moving='source "$ROOT/lib/dot/ui-progress.sh"; ui_init; ui_motion_ok() { :; }; _ui_animation_begin() { :; }; _ui_animation_end() { :; }; UI_COLOR=0; _GL_SPINNER=(a b c); sleep() { ((++n < 5)) || exit 0; }; n=0; '
with_lib lib/dot/ui.sh "$moving"'ui_spinner_start work; wait'
assert_equals "0|a b c a b" "$RC|$(tr -d '\r' <<<"$OUT" | sed 's/ work//g; s/  */ /g; s/^ //; s/ $//')" "through every frame, and round again"
with_lib lib/dot/ui.sh "$moving"'kill() { ((n < 4)); }; _ui_run_animate 1 work 0 1'
assert_equals "0|a b c a" "$RC|$(tr -d '\r' <<<"$OUT" | sed 's/ work//g; s/  */ /g; s/^ //; s/ $//')" "with a command as with a wait"

test_start "work_behind_a_spinner_is_judged_by_its_status"
with_lib lib/dot/ui.sh "$moving"'_ui_run_animate() { :; }; ui_ok() { echo "ok $1"; }; ui_fail() { echo "fail $1"; }; ui_run_cmd a 0 1 true; rc=0; ui_run_cmd b 0 1 "$BASH" -c "exit 7" || rc=$?; echo "$rc"'
assert_equals "0|ok a
fail b
7" "$RC|$OUT" "and keeps it"

test_start "a_screen_reader_gets_words_for_the_marks"
with_lib lib/dot/ui.sh 'show() { ui_header "a → b"; ui_section "c · d"; ui_info "e…" "f — g"; }; DOTFILES_ACCESSIBILITY=1 show; show | grep -c "[→·…—]"'
assert_equals "0|--- a -> b ---
== c - d ==
  [INFO] e...                                f - g
3" "$RC|$OUT" "in a heading, a label and its detail; others see the marks"

test_start "a_file_has_no_width"
with_lib lib/dot/ui.sh 'source "$ROOT/lib/dot/ui-table.sh"; stty() { echo "24 80"; }; rc=0; _ui_table_width || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "a table in it is kept whole"

test_start "every_kind_of_line_is_printed"
with_lib lib/dot/ui.sh 'ui_meta a b; ui_cmd "dot x" "c → d"; ui_kv e "f → g"; ui_bullet "h → i"'
marks="$OUT"
with_lib lib/dot/ui.sh 'export DOTFILES_ACCESSIBILITY=1; ui_meta a b; ui_cmd "dot x" "c → d"; ui_kv e "f → g"; ui_bullet "h → i"'
assert_equals "0|4" "$RC|$(grep -c . <<<"$marks")" "one each"
assert_equals "0|  [INFO] a              b
  - dot x            c -> d
  e              f -> g" "$RC|$(sed '$d' <<<"$OUT")" "with words for the marks where a screen reader reads"

test_start "mise_draws_no_bar_where_nothing_may_move"
with_lib tests/framework/assertions.sh 'unset CLX_NO_PROGRESS; bar() { DOTFILES_NO_MOTION="$1" "$BASH" -c "source \"$ROOT/lib/dot/ui.sh\"; echo \"\${CLX_NO_PROGRESS:-moves}\""; }; bar 0; bar 1'
assert_equals "0|moves
1" "$RC|$OUT" "and is left alone elsewhere"

test_start "a_look_at_a_name_leaves_the_shell_as_it_was"
with_lib lib/dot/log.sh 'for name in _dot_log_secret_key _dot_names_a_secret; do for was in -s -u; do for word in TOKEN plain; do
  shopt "$was" nocasematch; found=no; ! "$name" "$word" || found=yes; now=-u; ! shopt -q nocasematch || now=-s; echo "$found $was $now"; done; done; done'
once="yes -s -s
no -s -s
yes -u -u
no -u -u"
assert_equals "0|$once
$once" "$RC|$OUT" "whether it tells upper from lower case or not"

print_summary
