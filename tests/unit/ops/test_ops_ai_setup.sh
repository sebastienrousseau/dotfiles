#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

TEST_SCRIPT="$REPO_ROOT/plugins/ai/libexec/ai-setup.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "ai_setup_exists"
assert_file_exists "$TEST_SCRIPT" "ai-setup.sh should exist"

# Without a terminal, a --version probe runs and a login is skipped. A copy of
# the script runs beside roster data where only crush has a login.
test_start "ai_setup_probes_versions_and_skips_logins"
ai_bin="$DOTFILES_COV_TMPDIR/ai-bin"
ai_log="$DOTFILES_COV_TMPDIR/ai.log"
mkdir -p "$ai_bin"
for tool in copilot crush; do
  printf '#!/usr/bin/env bash\necho "%s $*" >>"%s"\n' "$tool" "$ai_log" >"$ai_bin/$tool"
  chmod +x "$ai_bin/$tool"
done
login_tree="$DOTFILES_COV_TMPDIR/login-tree"
mkdir -p "$login_tree/plugins/ai/libexec" "$login_tree/lib"
cp "$TEST_SCRIPT" "$login_tree/plugins/ai/libexec/ai-setup.sh"
trace_copy "$REPO_ROOT/lib/dot" "$login_tree/lib/dot"
# Copilot keeps its sign-in in the keyring, so it signs in inside the sandbox;
# here a stand-in for that says how it was called.
printf '#!/bin/sh\necho "box $*" >>"%s"\n[ -d "$4" ] && [ -z "$(ls -A "$4")" ] && echo "$4" >"%s.folder"\n' "$ai_log" "$ai_log" \
  >"$login_tree/lib/dot/agent-sandbox.sh"
cat "$login_tree/lib/dot/data/ai-roster.sh" >"$DOTFILES_COV_TMPDIR/roster.sh"
printf "AI_ROSTER_LOGIN_OF=\$'crush=crush login\\\\n'\n" >>"$login_tree/lib/dot/data/ai-roster.sh"
ai_rc=0
ai_out="$(PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$login_tree/plugins/ai/libexec/ai-setup.sh" </dev/null 2>&1)" || ai_rc=$?
assert_equals "0" "$ai_rc" "a missing tool does not fail the run"
assert_equals "copilot --version" "$(cat "$ai_log" 2>&1)" "only the version probe ran"
assert_contains "non-interactive shell; skipping login. Run 'crush login'" "$ai_out" "the login is named, not run"
assert_contains "Binary not found" "$ai_out" "a missing tool is reported"
assert_contains "1 of " "$ai_out" "copilot is ready, crush still needs its login"
assert_equals "no" "$([[ "$ai_out" == *"All tools are ready"* ]] && echo yes || echo no)" "the others are not called ready"
: >"$ai_log"

# ai_login ARGS...: `dot ai login` with no agent installed but what is in ai_bin.
ai_login() {
  ai_rc=0
  ai_out="$(PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$TEST_SCRIPT" "$@" </dev/null 2>&1)" || ai_rc=$?
}

test_start "ai_setup_fails_when_a_named_tool_is_not_ready"
ai_login goose
assert_equals "1" "$ai_rc" "a tool that is not installed"
assert_contains "No tool is ready" "$ai_out" "the summary agrees"
printf '#!/usr/bin/env bash\nexit 3\n' >"$ai_bin/goose"
printf '#!/usr/bin/env bash\necho "aider $*" >>"%s"\n' "$ai_log" >"$ai_bin/aider"
chmod +x "$ai_bin/goose" "$ai_bin/aider"
ai_login aider goose
assert_equals "1" "$ai_rc" "a tool whose check fails"
assert_contains "1 of 2 tools ready" "$ai_out" "the other one is counted"
rm -f "${ai_bin:?}/goose"
: >"$ai_log"

# The tools come from the roster: crush, which the hand-kept list never
# had, is checked too, and naming tools runs only those.
test_start "ai_setup_covers_every_roster_tool"
crush_log="$DOTFILES_COV_TMPDIR/crush.log"
printf '#!/usr/bin/env bash\necho "crush $*" >>"%s"\n' "$crush_log" >"$ai_bin/crush"
: >"$crush_log"
chmod +x "$ai_bin/crush"
PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$TEST_SCRIPT" </dev/null >/dev/null 2>&1 || true
assert_contains "aider --version" "$(cat "$ai_log" 2>&1)" "a roster tool outside the old list is checked"
assert_equals "" "$(cat "$crush_log" 2>&1)" "a login needs a terminal"

test_start "ai_setup_named_tools_only"
: >"$ai_log"
: >"$crush_log"
ai_out="$(PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$TEST_SCRIPT" aider </dev/null 2>&1)"
assert_equals "aider --version" "$(cat "$ai_log" 2>&1)" "the named tool runs"
assert_equals "" "$(cat "$crush_log" 2>&1)" "the others do not"
assert_equals "no" "$([[ "$ai_out" == *"Claude Code"* ]] && echo yes || echo no)" "nor are they listed"

# A terminal is not to be had in a test: what it decides is asked once.
test_start "ai_setup_signs_in_where_the_agent_can_read_it"
cp "$DOTFILES_COV_TMPDIR/roster.sh" "$login_tree/lib/dot/data/ai-roster.sh"
trace_moved "$TEST_SCRIPT" "$login_tree/plugins/ai/libexec/ai-setup.sh" '! -t 0' '! -e /dev/null'
: >"$ai_log"
: >"$crush_log"
ai_rc=0
PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$login_tree/plugins/ai/libexec/ai-setup.sh" copilot crush </dev/null >/dev/null 2>&1 || ai_rc=$?
assert_equals "0" "$ai_rc" "both are ready"
assert_equals "crush login" "$(cat "$crush_log")" "crush keeps its sign-in in a file: a plain login"
assert_contains "box --agent copilot --workspace " "$(cat "$ai_log")" "copilot signs in inside the sandbox"
assert_contains " -- copilot login" "$(cat "$ai_log")" "with its own login"
folder="$(cat "$ai_log.folder" 2>&1)"
assert_equals "/" "${folder:0:1}" "in an empty folder"
assert_equals "gone" "$([[ -e "$folder" ]] && echo there || echo gone)" "which is removed after it"

test_start "ai_setup_leaves_out_what_the_person_says_no_to"
printf 'ui_can_ask() { return 0; }\n' >>"$login_tree/lib/dot/ui-ask.sh"
: >"$ai_log"
: >"$crush_log"
printf 'n\n%.0s' {1..40} >"$DOTFILES_COV_TMPDIR/no"
ai_rc=0
ai_out="$(PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$login_tree/plugins/ai/libexec/ai-setup.sh" <"$DOTFILES_COV_TMPDIR/no" 2>&1)" || ai_rc=$?
assert_equals "0" "$ai_rc" "that is no failure"
assert_contains "left as it is" "$ai_out" "it says so"
assert_equals "aider --version" "$(cat "$ai_log" "$crush_log")" "nobody is signed in, the rest is checked"

test_start "ai_setup_unknown_tool_is_a_usage_error"
ai_rc=0
ai_out="$(PATH="$ai_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" bash "$TEST_SCRIPT" nosuchtool </dev/null 2>&1)" || ai_rc=$?
assert_equals "2" "$ai_rc" "an unknown tool exits 2"
assert_contains "'nosuchtool' is not a roster tool" "$ai_out" "and is named"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
