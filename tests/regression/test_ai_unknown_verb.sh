#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: a8aa1290 (F89 / P0.8: `dot ai upgrade` ran claude with prompt "upgrade")
# Regression: _ai_other_verb sent every unmatched first word to _ai_oneshot,
# so a mistyped verb like `dot ai upgrade` or `dot ai instal` launched claude
# and spent a model call instead of refusing with a suggestion.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-unknown-verb.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$WORK/home/.config" "$WORK/home/.local/bin"
CALLS="$WORK/claude.calls"
cat >"$WORK/bin/claude" <<EOF
#!/usr/bin/env bash
stdin_data=""
[[ ! -t 0 ]] && stdin_data="\$(cat)"
printf 'ARGS:%s STDIN:%s\n' "\$*" "\$stdin_data" >>"$CALLS"
exit 0
EOF
chmod +x "$WORK/bin/claude"

run_ai() {
  : >"$CALLS"
  rc=0
  out="$(HOME="$WORK/home" PATH="$WORK/bin:$PATH" NO_COLOR=1 \
    bash "$REPO_ROOT/plugins/ai/dot-ai" "$@" 2>"$WORK/err")" || rc=$?
  err="$(cat "$WORK/err")"
}

test_start "dot_ai_upgrade_refuses_without_invoking_claude"
run_ai upgrade
assert_equals 2 "$rc" "dot ai upgrade exits 2"
assert_equals "" "$out" "nothing on stdout"
assert_contains "did you mean 'dot ai update'?" "$err" "stderr suggests dot ai update"
assert_equals "" "$(cat "$CALLS")" "claude was never invoked"

test_start "dot_ai_near_miss_typo_refuses_with_suggestion"
run_ai instal
assert_equals 2 "$rc" "dot ai instal exits 2"
assert_contains "did you mean 'dot ai install'?" "$err" "stderr suggests dot ai install"
assert_equals "" "$(cat "$CALLS")" "claude was never invoked on typo"

test_start "dot_ai_multiword_prompt_still_runs_oneshot"
run_ai "fix this"
assert_equals 0 "$rc" "multi-word prompt exits 0"
assert_contains "fix this" "$(cat "$CALLS")" "claude receives multi-word prompt"

test_start "dot_ai_unrelated_single_word_prompt_still_runs_oneshot"
run_ai "summarise"
assert_equals 0 "$rc" "unrelated single-word prompt exits 0"
assert_contains "summarise" "$(cat "$CALLS")" "claude receives unrelated prompt"

test_start "dot_ai_explicit_agent_with_prompt_still_runs_oneshot"
run_ai claude "hello world"
assert_equals 0 "$rc" "explicit agent prompt exits 0"
assert_contains "hello world" "$(cat "$CALLS")" "claude receives explicit agent prompt"

test_start "a_mistyped_agent_is_not_sent_to_claude_as_a_prompt"
for words in "cloude" "codx|fix the bug"; do
  IFS='|' read -ra args <<<"$words"
  run_ai run "${args[@]}"
  assert_equals 2 "$rc" "dot ai run ${args[0]} exits 2"
  assert_contains "there is no agent '${args[0]}'; did you mean 'c" "$err" "names the agent it looks like"
  assert_equals "" "$(cat "$CALLS")" "no agent was started"
done

test_start "a_word_that_is_near_no_agent_is_a_prompt"
run_ai run explain
assert_equals 0 "$rc" "one word can be a prompt"
run_ai run code review this
assert_contains "code review this" "$(cat "$CALLS")" "words without quotes stay a prompt"

test_start "ls_synonym_suggests_list_without_invoking_model"
run_ai ls
assert_equals 2 "$rc" "dot ai ls exits 2"
assert_contains "dot ai list" "$err" "suggests dot ai list"
assert_equals "" "$(cat "$CALLS")" "no agent binary invoked for ls"

test_start "non_alpha_leading_token_not_refused_as_verb"
run_ai 1upgrade
assert_equals 0 "$rc" "leading-digit token passes through to agent"
assert_contains "1upgrade" "$(cat "$CALLS")" "agent receives leading-digit prompt"

test_start "single_known_roster_tool_not_refused_as_verb"
run_ai claude
assert_not_equals 2 "$rc" "bare known roster tool is not refused as unknown verb"

test_summary
