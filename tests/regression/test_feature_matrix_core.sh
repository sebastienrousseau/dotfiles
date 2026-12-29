#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: GH-881
# Regression: FEATURE-MATRIX coverage for the bin/dot dispatcher and the
# core.sh command group (sync/apply/update/add/diff/status/cd/edit/commit/
# uninstall), plus the dispatcher-level behaviours every other command
# inherits: the universal --help intercept, the route table's flag aliases,
# unknown-command handling, user-supplied commands, and the two environment
# variables that change the CLI's own rendering.
#
# Each function here backs one row of docs/reference/FEATURE-MATRIX.md and is
# verified to exist by scripts/qa/check-feature-matrix.sh.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/feature_matrix_lib.sh"

trap fm_sandbox_teardown EXIT
fm_sandbox_setup

# ── dispatcher: version ────────────────────────────────────────────────────

test_fm_version_reports_the_release() {
  test_start "fm_version"
  fm_run version
  fm_expect_rc 0
  test_start "fm_version_reports_dotfiles_version"
  fm_expect_out_matches '\.dotfiles [0-9]+\.[0-9]+\.[0-9]+'
}

test_fm_version_long_flag() {
  test_start "fm_version_long_flag"
  fm_run --version
  fm_expect_rc 0
  # One parseable line, `dot <version>`; `dot version` keeps the banner (D10).
  test_start "fm_version_long_flag_matches_subcommand"
  fm_expect_out_matches '^dot [0-9]+\.[0-9]+\.[0-9]+$'
  assert_equals "1" "$(printf '%s\n' "$FM_OUT" | wc -l | tr -d ' ')" "one line"
}

test_fm_version_short_flag() {
  test_start "fm_version_short_flag"
  fm_run -V
  fm_expect_rc 0
  test_start "fm_version_short_flag_matches_subcommand"
  fm_expect_out_matches '^dot [0-9]+\.[0-9]+\.[0-9]+$'
  assert_equals "1" "$(printf '%s\n' "$FM_OUT" | wc -l | tr -d ' ')" "one line"
}

# ── dispatcher: help ───────────────────────────────────────────────────────

test_fm_help_overview() {
  test_start "fm_help_overview"
  fm_run help
  fm_expect_rc 0
  test_start "fm_help_overview_has_start_here"
  fm_expect_out "Usage: dot <domain> [object] <verb>"
}

test_fm_help_no_args() {
  test_start "fm_help_no_args"
  fm_run
  fm_expect_rc 0
  test_start "fm_help_no_args_shows_overview"
  fm_expect_out "Usage: dot <domain> [object] <verb>"
}

test_fm_help_long_flag() {
  test_start "fm_help_long_flag"
  fm_run --help
  fm_expect_rc 0
  test_start "fm_help_long_flag_shows_overview"
  fm_expect_out "Usage: dot <domain> [object] <verb>"
}

test_fm_help_short_flag() {
  test_start "fm_help_short_flag"
  fm_run -h
  fm_expect_rc 0
  test_start "fm_help_short_flag_shows_overview"
  fm_expect_out "Usage: dot <domain> [object] <verb>"
}

test_fm_help_all() {
  test_start "fm_help_all"
  fm_run help all
  fm_expect_rc 0
  test_start "fm_help_all_lists_full_reference"
  fm_expect_out "dot system update"
  # Commands are grouped under one heading per domain.
  test_start "fm_help_all_groups_commands_under_sections"
  fm_expect_out "dot doctor"
  test_start "fm_help_all_prints_each_section_once"
  local repeated
  repeated="$(printf '%s\n' "$FM_OUT" | grep -E '^dot [a-z]+$' | sort | uniq -d)"
  if [[ -n "$(printf '%s\n' "$FM_OUT" | grep -E '^dot [a-z]+$')" && -z "$repeated" ]]; then
    fm_pass "every domain heading appears once"
  else
    fm_fail "no headings, or repeated: ${repeated:-none found}"
  fi
  # `help all` is the source the command index is generated from, so it has to
  # stay substantially larger than the overview.
  test_start "fm_help_all_is_larger_than_overview"
  local all_lines
  all_lines="$(printf '%s' "$FM_OUT" | wc -l | tr -d ' ')"
  fm_run help
  local overview_lines
  overview_lines="$(printf '%s' "$FM_OUT" | wc -l | tr -d ' ')"
  if [[ "$all_lines" -gt "$overview_lines" ]]; then
    fm_pass "$all_lines > $overview_lines lines"
  else
    fm_fail "help all ($all_lines lines) is not larger than help ($overview_lines)"
  fi
}

test_fm_help_topic() {
  test_start "fm_help_topic"
  fm_run help doctor check
  fm_expect_rc 0
  test_start "fm_help_topic_names_the_command"
  fm_expect_out "dot doctor check"
  test_start "fm_help_topic_has_summary"
  fm_expect_out "Run every health check"
}

test_fm_help_unknown_topic() {
  test_start "fm_help_unknown_topic"
  fm_run help definitely-not-a-command
  fm_expect_rc 64 # a usage error (ADR-020 N10)
  test_start "fm_help_unknown_topic_says_so"
  assert_equals "dot: no help topic or command matches 'definitely-not-a-command' [dot.cli.E0005]
usage: dot help [<domain>|all|<term>]" "$FM_ERR" "the error and usage line, on stderr"
  assert_equals "" "$FM_OUT" "nothing on stdout"
}

test_fm_help_universal_intercept() {
  # The 2026-07 audit: `dot <cmd> --help` used to run the command. The
  # dispatcher now intercepts before routing. `edit` is the sharpest probe —
  # unintercepted it would exec $EDITOR — and `upgrade` the most expensive.
  local cmd
  for cmd in edit "system update" "config apply" "doctor backup"; do
    test_start "fm_help_universal_intercept_${cmd// /_}"
    # shellcheck disable=SC2086 # a spelling is words
    fm_run $cmd --help
    if [[ "$FM_RC" -ne 0 ]]; then
      fm_fail "dot $cmd --help exited $FM_RC"
      continue
    fi
    if [[ "$FM_OUT" != *"dot $cmd"* ]]; then
      fm_fail "dot $cmd --help did not render help for '$cmd'"
      continue
    fi
    fm_pass
  done

  # -h is the same path.
  test_start "fm_help_universal_intercept_short_flag"
  fm_run edit -h
  fm_expect_rc 0

  # And the intercept must not have written anything: $EDITOR is a recording
  # stub for this check, and must never have been invoked.
  fm_stub fm-editor "printf 'RAN\\n' >>'$FM_SANDBOX/editor-ran.log'"
  test_start "fm_help_universal_intercept_does_not_spawn_editor"
  EDITOR="$FM_SANDBOX/bin/fm-editor" fm_run edit --help
  if [[ -e "$FM_SANDBOX/editor-ran.log" ]]; then
    fm_fail "dot edit --help spawned \$EDITOR"
  else
    fm_pass "editor never invoked"
  fi
}

# ── dispatcher: search ─────────────────────────────────────────────────────

test_fm_search_finds_the_command() {
  test_start "fm_search"
  fm_run help theme
  fm_expect_rc 0
  test_start "fm_search_finds_matching_command"
  fm_expect_out "theme"
}

test_fm_search_missing_keyword() {
  # `dot search` became `dot help`: with no term it is the overview.
  test_start "fm_search_missing_keyword"
  fm_run help
  fm_expect_rc 0
  test_start "fm_search_missing_keyword_prints_usage"
  fm_expect_out "dot help <term>"
}

test_fm_search_no_match() {
  test_start "fm_search_no_match"
  fm_run help zzz-no-such-command-zzz
  fm_expect_rc 64 # a usage error (ADR-020 N10)
  test_start "fm_search_no_match_says_so"
  assert_contains "dot: no help topic or command matches 'zzz-no-such-command-zzz'" "$FM_ERR" "says so on stderr"
  assert_equals "" "$FM_OUT" "nothing on stdout"
}

# ── dispatcher: unknown + user commands ────────────────────────────────────

test_fm_unknown_command() {
  test_start "fm_unknown_command"
  fm_run zzz-not-a-command
  fm_expect_rc 127 # N10: unknown command
  test_start "fm_unknown_command_message"
  assert_equals "dot: 'dot zzz-not-a-command' is not a command; run 'dot help' [dot.cli.E0001]" "$FM_ERR" "the one message, on stderr"
}

test_fm_user_custom_command() {
  local dir="$XDG_CONFIG_HOME/dotfiles/commands"
  mkdir -p "$dir"
  printf '#!/usr/bin/env bash\nprintf "custom-ran:%%s\\n" "${1:-}"\nexit 7\n' \
    >"$dir/fmdemo.sh"

  # User commands are off unless DOT_ALLOW_PATH_PLUGINS=1 (ADR-016).
  test_start "fm_user_custom_command"
  DOT_ALLOW_PATH_PLUGINS=1 fm_run fmdemo hello
  fm_expect_out "custom-ran:hello"

  # A user command's exit code must reach the caller, and its `exit` must not
  # kill the dispatcher (bin/dot sources it in a subshell for exactly this).
  test_start "fm_user_custom_command_propagates_exit_code"
  fm_expect_rc 7

  rm -rf "$dir"
}

# ── dispatcher: rendering environment ──────────────────────────────────────

test_fm_env_dotfiles_show_logo() {
  test_start "fm_env_dotfiles_show_logo_suppresses_banner"
  DOTFILES_SHOW_LOGO=0 fm_run version
  if [[ "$FM_OUT" == *"◈"* ]]; then
    fm_fail "banner glyph still printed with DOTFILES_SHOW_LOGO=0"
  else
    fm_pass "no banner"
  fi
  test_start "fm_env_dotfiles_show_logo_still_reports_version"
  fm_expect_out_matches '\.dotfiles [0-9]+\.'
}

test_fm_env_no_color() {
  test_start "fm_env_no_color"
  NO_COLOR=1 fm_run version
  fm_expect_rc 0
  test_start "fm_env_no_color_strips_ansi"
  if printf '%s' "$FM_OUT" | grep -q $'\033\['; then
    fm_fail "ANSI escape sequences present despite NO_COLOR=1"
  else
    fm_pass "no ANSI escapes"
  fi
}

# ── core.sh ────────────────────────────────────────────────────────────────

# `dot sync --check` previews (chezmoi diff) and never applies; it used to
# forward --check to chezmoi apply. A logging chezmoi stub records what ran.
test_fm_sync_check_previews_only() {
  local log="$FM_SANDBOX/sync-chezmoi.log"
  : >"$log"
  fm_stub chezmoi "printf '%s\\n' \"\$*\" >>'$log'; exit 0"
  test_start "fm_sync"
  fm_run sync --check
  fm_expect_rc 0
  test_start "fm_sync_check_previews_with_diff"
  assert_contains "diff" "$(cat "$log")" "sync --check runs chezmoi diff"
  test_start "fm_sync_check_never_applies"
  assert_false "grep -q '^apply' '$log'" "sync --check never runs chezmoi apply"
  fm_stub chezmoi 'exit 0' # the harness default
}

test_fm_apply_is_an_alias_of_sync() {
  test_start "fm_apply"
  fm_run apply --dry-run
  fm_expect_rc 0
  test_start "fm_apply_is_alias_of_sync"
  fm_expect_any "Applying dotfiles" "Chezmoi apply"
}

# The dotfiles-only update; `dot update` is now `dot system update` (ADR-020).
test_fm_update_announces_itself() {
  test_start "fm_update"
  fm_run config update
  fm_expect_rc 0
  test_start "fm_update_announces_update"
  fm_expect_any "Updating" "update"
}

test_fm_add_takes_a_file() {
  printf 'demo\n' >"$FM_SANDBOX/work/added.txt"
  test_start "fm_add"
  fm_run config add "$FM_SANDBOX/work/added.txt"
  fm_expect_rc 0
  test_start "fm_add_no_breakage"
  fm_expect_no_forbidden
}

test_fm_add_usage() {
  test_start "fm_add_usage"
  fm_run config add
  fm_expect_rc 64 # a usage error (ADR-020 N10)
  test_start "fm_add_usage_message"
  assert_contains "usage: dot config add <file>" "$FM_ERR" "the usage line, on stderr"
}

test_fm_diff_runs_clean() {
  test_start "fm_diff"
  fm_run diff
  fm_expect_rc 0
  test_start "fm_diff_no_breakage"
  fm_expect_no_forbidden
}

test_fm_status_reports_a_clean_tree() {
  test_start "fm_status"
  fm_run status
  fm_expect_rc 0
  test_start "fm_status_reports_clean_tree"
  fm_expect_out "Clean"
}

test_fm_status_drift() {
  # A drifted tree must surface chezmoi's report rather than claiming clean.
  fm_stub chezmoi 'if [[ "$1" == status ]]; then printf " M .zshrc\n"; fi; exit 0'
  test_start "fm_status_drift"
  fm_run status
  fm_expect_rc 0
  test_start "fm_status_drift_lists_the_file"
  fm_expect_out ".zshrc"
  test_start "fm_status_drift_does_not_claim_clean"
  if [[ "$FM_OUT" == *"no local drift"* ]]; then
    fm_fail "reported a clean tree while chezmoi listed drift"
  else
    fm_pass
  fi
  fm_stub chezmoi 'exit 0'
}

test_fm_cd_prints_a_folder() {
  test_start "fm_cd"
  fm_run cd
  fm_expect_rc 0
  test_start "fm_cd_prints_an_existing_directory"
  if [[ -d "$FM_OUT" ]]; then
    fm_pass "$FM_OUT"
  else
    fm_fail "not a directory: '$FM_OUT'"
  fi
}

test_fm_edit_opens_the_editor() {
  test_start "fm_edit"
  EDITOR=true fm_run edit
  fm_expect_rc 0
}

test_fm_env_editor() {
  # $EDITOR must receive the source directory as its argument.
  fm_stub fm-editor "printf '%s\\n' \"\$1\" >'$FM_SANDBOX/edited-path'"
  test_start "fm_env_editor"
  EDITOR="$FM_SANDBOX/bin/fm-editor" fm_run edit
  fm_expect_rc 0
  test_start "fm_env_editor_receives_source_dir"
  if [[ -s "$FM_SANDBOX/edited-path" ]] && [[ -d "$(cat "$FM_SANDBOX/edited-path")" ]]; then
    fm_pass "$(cat "$FM_SANDBOX/edited-path")"
  else
    fm_fail "\$EDITOR was not called with the source directory"
  fi
  rm -f "$FM_SANDBOX/edited-path"
}

test_fm_commit_refuses_without_staged_changes() {
  local repo="$FM_SANDBOX/work/commitrepo"
  mkdir -p "$repo"
  git -C "$repo" init -q 2>/dev/null || true
  # git-ai-commit refuses twice before it would talk to a model: no provider,
  # then nothing staged. Which refusal fires first used to depend on the host
  # (a developer machine has a provider, a CI runner does not), so this row
  # names the provider explicitly and makes it a recording stub. That leaves
  # one deterministic path — the staged-changes refusal — and the stub proves
  # the refusal happens before the model would have been called.
  fm_stub claude "printf 'RAN %s\\n' \"\$*\" >>'$FM_SANDBOX/provider-ran.log'"
  rm -f "$FM_SANDBOX/provider-ran.log"
  test_start "fm_commit"
  # Not a `( cd … && fm_run )` subshell: fm_run's captured output would not
  # survive it, and the assertions below would silently read a stale run.
  local prev_pwd="$PWD"
  cd "$repo" || return 0
  GIT_AI_PROVIDER=claude fm_run config save
  cd "$prev_pwd" || return 0
  fm_expect_rc 1
  test_start "fm_commit_refuses_without_staged_changes"
  fm_expect_out "No staged changes"
  test_start "fm_commit_does_not_invoke_the_provider"
  if [[ -e "$FM_SANDBOX/provider-ran.log" ]]; then
    fm_fail "provider was invoked with nothing staged: $(head -1 "$FM_SANDBOX/provider-ran.log")"
  else
    fm_pass "provider never invoked"
  fi
  rm -f "$FM_SANDBOX/bin/claude"
}

# ── run ────────────────────────────────────────────────────────────────────

echo ""
echo "── FEATURE-MATRIX: dispatcher + core ──"
echo ""

test_fm_version_reports_the_release
test_fm_version_long_flag
test_fm_version_short_flag
test_fm_help_overview
test_fm_help_no_args
test_fm_help_long_flag
test_fm_help_short_flag
test_fm_help_all
test_fm_help_topic
test_fm_help_unknown_topic
test_fm_help_universal_intercept
test_fm_search_finds_the_command
test_fm_search_missing_keyword
test_fm_search_no_match
test_fm_unknown_command
test_fm_user_custom_command
test_fm_env_dotfiles_show_logo
test_fm_env_no_color
test_fm_sync_check_previews_only
test_fm_apply_is_an_alias_of_sync
test_fm_update_announces_itself
test_fm_add_takes_a_file
test_fm_add_usage
test_fm_diff_runs_clean
test_fm_status_reports_a_clean_tree
test_fm_status_drift
test_fm_cd_prints_a_folder
test_fm_edit_opens_the_editor
test_fm_env_editor
test_fm_commit_refuses_without_staged_changes

fm_finish
