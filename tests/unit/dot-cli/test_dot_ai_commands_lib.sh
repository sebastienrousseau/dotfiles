#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Behavioural coverage for plugins/ai/libexec/ai/ai-commands.sh — the `dot ai` subcommand
# bodies. The library is sourced the way ai.sh sources it (utils.sh first),
# with `run_ai_with_context` supplied by the caller as ai.sh does.
#
# Every AI CLI, the gateway helper and the /vibe delegator are sandbox stubs
# that record their argv, so provider dispatch, install mapping and the cost
# and cost paths are asserted without a single real tool or network call.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

AI_COMMANDS="$REPO_ROOT/plugins/ai/libexec/ai/ai-commands.sh"
REAL_BASH="$(command -v bash)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

BIN="$DOTFILES_COV_TMPDIR/bin"
OUTF="$DOTFILES_COV_TMPDIR/ai-out.txt"
ERRF="$DOTFILES_COV_TMPDIR/ai-err.txt"
export AI_CALLS="$DOTFILES_COV_TMPDIR/ai-calls.txt"

# stub <name> — a recording stub that also echoes any stdin it is given, and
# has a version.
stub() {
  cat >"$BIN/$1" <<STUB
#!$REAL_BASH
printf '$1 %s\\n' "\$*" >>"\$AI_CALLS"
if [[ ! -t 0 ]]; then
  while IFS= read -r _l || [[ -n "\$_l" ]]; do printf '$1-stdin %s\\n' "\$_l" >>"\$AI_CALLS"; done
fi
[[ "\$*" != --version ]] || echo 1.0
exit 0
STUB
  chmod +x "$BIN/$1"
}

for t in claude codex copilot agy goose crush amp kimi perplexity cn cline \
  sgpt ollama opencode aider autohand vibe qwen \
  dot-ai-proxy dot-ai-serve mise; do
  stub "$t"
done

# run_ai_with_context is defined by the ai.sh dispatcher, not by the library;
# provide the same seam here so _ai_oneshot can be exercised.
ai() {
  : >"$AI_CALLS"
  (
    source "$REPO_ROOT/lib/dot/utils.sh"
    source "$REPO_ROOT/lib/dot/source-tree.sh"
    run_ai_with_context() {
      printf 'run_ai_with_context %s\n' "$*" >>"$AI_CALLS"
    }
    source "$AI_COMMANDS"
    source "${AI_COMMANDS%/*}/watch-service.sh"
    source "${AI_COMMANDS%/*}/doctor.sh"
    "$@"
  ) >"$OUTF" 2>"$ERRF" </dev/null
  RC=$?
  # stderr goes to a file and is replayed to ours: redirecting it away would
  # take the child's xtrace with it, losing the coverage of every line the
  # failing path executed.
  [[ "${DOTFILES_COV_ECHO_STDERR:-0}" == "1" ]] && cat "$ERRF" >&2
  return 0
}
out_has() { assert_file_contains "$OUTF" "$1" "${2:-output contains $1}"; }
err_has() { assert_file_contains "$ERRF" "$1" "${2:-stderr contains $1}"; }
called() { assert_file_contains "$AI_CALLS" "$1" "invoked $1"; }

# ai_min — same, but with PATH cut down to the sandbox stubs plus the system
# directories. The host running this suite really does have some of the roster
# installed, so the "not installed" branches need everything else hidden.
# bash is linked into the sandbox rather than adding its directory: on macOS
# that is /opt/homebrew/bin, which also holds real roster tools.
ln -sf "$REAL_BASH" "$BIN/bash"
ai_min() {
  PATH="$BIN:/usr/bin:/bin:/usr/sbin:/sbin" ai "$@"
}

test_start "library_exists_and_parses"
assert_file_exists "$AI_COMMANDS" "ai-commands.sh must exist"
assert_true "bash -n '$AI_COMMANDS'" "valid bash syntax"

# ── provider dispatch ───────────────────────────────────────────────────
test_start "claude_receives_the_prompt_on_stdin"
ai _ai_invoke_provider claude "write a test"
assert_equals 0 "$RC" "rc"
called "claude-stdin write a test"
called "claude --print"

test_start "flag_style_providers_get_the_prompt_as_an_argument"
ai _ai_invoke_provider copilot "hello"
assert_equals 0 "$RC" "rc"
called "copilot -sp hello"
ai _ai_invoke_provider goose "hello"
called "goose run -t hello"
ai _ai_invoke_provider crush "hello"
called "crush run hello"
ai _ai_invoke_provider amp "hello"
called "amp -x hello"
ai _ai_invoke_provider kimi "hello"
called "kimi -p hello --quiet"
ai _ai_invoke_provider continue "hello"
called "cn -p hello"
# cline left the roster in v0.2.571 (its npm dependency tree lost its
# provenance): with a cline on PATH, dot ai still refuses to run it.
ai _ai_invoke_provider cline "hello"
assert_equals "2|no" "$RC|$(grep -q '^cline ' "$AI_CALLS" 2>/dev/null && echo yes || echo no)" \
  "cline is an unsupported tool, and is not run"

test_start "a_perplexity_run_reports_its_exit_status"
ai _ai_invoke_provider perplexity "hello"
assert_equals 0 "$RC" "a run that worked is a success"
printf '#!%s\nexit 7\n' "$REAL_BASH" >"$BIN/perplexity"
ai _ai_invoke_provider perplexity "hello"
assert_equals 7 "$RC" "a failed run keeps its exit status"
stub perplexity

test_start "stdin_style_providers_pipe_the_prompt"
ai _ai_invoke_provider agy "hello"
called "agy chat"
ai _ai_invoke_provider perplexity "hello"
called "perplexity computer exec"
ai _ai_invoke_provider ollama "hello"
called "ollama run --hidethinking qwen3.5:4b"
DOTFILES_OLLAMA_MODEL="custom-model:small" ai _ai_invoke_provider ollama "hello"
called "ollama run --hidethinking custom-model:small"
ai _ai_invoke_provider opencode "hello"
called "opencode run hello"
ai _ai_invoke_provider aider "hello"
called "aider --no-pretty --no-check-update --no-show-release-notes --message hello"
ai _ai_invoke_provider qwen "hello"
called "qwen --prompt hello"
ai _ai_invoke_provider autohand "hello"
called "autohand --prompt hello"
ai _ai_invoke_provider codex "hello"
called "codex-stdin hello"
called "codex exec -"

test_start "an_agent_s_failure_is_the_command_s"
failing() {
  _ai_exec() { return 7; }
  _ai_invoke_provider "$1" "hello"
}
for t in claude codex copilot agy goose crush amp kimi perplexity continue ollama opencode aider autohand qwen; do
  ai failing "$t"
  assert_equals 7 "$RC" "$t"
done

test_start "an_unsupported_tool_is_rejected_with_rc2"
ai _ai_invoke_provider nosuchtool "hello"
assert_equals 2 "$RC" "rc"
err_has "Unsupported tool" "error"

test_start "retired_zai_is_rejected_with_rc2"
ai _ai_invoke_provider zai "hello"
assert_equals 2 "$RC" "rc"
err_has "Unsupported tool" "error"

# Dropped from the roster on 2026-12-11: dot ai could neither install nor
# update them.
test_start "retired_sgpt_and_vibe_are_rejected_with_rc2"
for tool in sgpt vibe; do
  ai _ai_invoke_provider "$tool" "hello"
  assert_equals 2 "$RC" "$tool rc"
  err_has "Unsupported tool" "$tool error"
done

test_start "a_failing_provider_propagates_its_exit_code"
for pair in claude:claude continue:cn; do
  cat >"$BIN/${pair#*:}" <<STUB
#!$REAL_BASH
exit 9
STUB
  chmod +x "$BIN/${pair#*:}"
  ai _ai_invoke_provider "${pair%%:*}" "hello"
  assert_equals 9 "$RC" "${pair%%:*}'s exit code reaches the caller"
  stub "${pair#*:}"
done

# ── oneshot ─────────────────────────────────────────────────────────────
test_start "oneshot_defaults_to_claude"
ai _ai_oneshot "explain this"
assert_equals 0 "$RC" "rc"
called "run_ai_with_context claude explain this"

test_start "oneshot_accepts_a_leading_tool_name"
ai _ai_oneshot codex "explain this"
assert_equals 0 "$RC" "rc"
called "run_ai_with_context codex explain this"

test_start "a_non_tool_first_word_stays_part_of_the_prompt"
ai _ai_oneshot "codexish prompt"
assert_equals 0 "$RC" "rc"
called "run_ai_with_context claude codexish prompt"

# ── cockpit / chat ──────────────────────────────────────────────────────
test_start "cockpit_runs_the_fallback_when_the_tui_is_absent"
ai bash -c 'source "$0"; cmd_ai_status() { echo "fallback ran"; }; _ai_cockpit' "$AI_COMMANDS"
assert_equals 0 "$RC" "rc"
out_has "fallback ran" "fallback output"

test_start "chat_without_a_tool_falls_back_to_status"
ai bash -c 'cmd_ai_status() { echo "status listing"; }; source "$0"; cmd_ai_chat' "$AI_COMMANDS"
assert_equals 0 "$RC" "rc"
out_has "status listing" "status shown"

test_start "chat_with_an_uninstalled_tool_reports_it"
ai cmd_ai_chat definitely-not-installed
assert_equals 1 "$RC" "rc"
err_has "not installed" "error"

# ── serve ───────────────────────────────────────────────────────────────
test_start "chat_ollama_uses_the_configured_local_model"
ai cmd_ai_chat ollama
assert_equals 0 "$RC" "rc"
called "ollama run qwen3.5:4b"
DOTFILES_OLLAMA_MODEL="custom-model:small" ai cmd_ai_chat ollama
called "ollama run custom-model:small"

test_start "serve_start_routes_the_roster_through_the_proxy"
ai _ai_serve
assert_equals 0 "$RC" "rc"
called "dot-ai-proxy start"
called "dot-ai-proxy local on"

test_start "serve_stop_unroutes_and_stops"
ai _ai_serve stop
assert_equals 0 "$RC" "rc"
called "dot-ai-proxy local off"
called "dot-ai-proxy stop"

test_start "serve_status_logs_and_setup_are_forwarded"
ai _ai_serve status
called "dot-ai-proxy status"
ai _ai_serve logs -f
called "dot-ai-proxy logs -f"
ai _ai_serve setup
called "dot-ai-proxy setup"

test_start "serve_rejects_an_unknown_subcommand"
ai _ai_serve nonsense
assert_equals 64 "$RC" "rc"
err_has "dot ai gateway serve [stop|status|logs|setup]" "usage"

test_start "serve_requires_the_proxy_helper"
rm -f "$BIN/dot-ai-proxy"
ai_min _ai_serve
assert_equals 1 "$RC" "rc"
out_has "dot-ai-proxy" "it is named"
stub dot-ai-proxy

# ── doctor ──────────────────────────────────────────────────────────────
test_start "doctor_says_when_claude_gives_no_answer"
printf '#!%s\n' "$REAL_BASH" >"$BIN/claude"
ai cmd_ai_doctor
assert_equals 1 "$RC" "a claude that says nothing is no healthy one"
err_has "claude --version gives no answer" "and the row says so"

test_start "doctor_reports_the_roster_and_the_gateway"
stub claude
export DOT_AGENT_SANDBOX=off # whether one works here is not what this tests
ai cmd_ai_doctor
assert_equals 0 "$RC" "rc"
out_has "AI doctor" "header"
out_has "claude CLI" "engine row"
out_has "gateway engine" "gateway row"
out_has "Roster" "roster tally"
called "dot-ai-proxy status"

test_start "doctor_flags_a_missing_engine_and_gateway"
NONE="$DOTFILES_COV_TMPDIR/noroster"
mkdir -p "$NONE"
ln -sf "$REAL_BASH" "$NONE/bash"
for c in printf cat sed grep tr cut awk dirname basename head tty locale uname date \
  rm mkdir realpath readlink mktemp chmod wc touch sort id; do
  p="$(command -v "$c" 2>/dev/null)" && ln -sf "$p" "$NONE/$c"
done
PATH="$NONE" ai cmd_ai_doctor
assert_equals 0 "$RC" "rc"
out_has "not installed (the gateway engine needs it)" "engine missing"
out_has "gateway engine" "gateway missing"
# The roster's own size, so adding or removing a tool needs no edit here.
roster_size="$(source "$REPO_ROOT/lib/dot/data/ai-roster.sh" && echo "${#AI_ROSTER_NAMES[@]}")"
out_has "0/$roster_size tools installed" "empty roster"
out_has "0/5 suite tools" "empty ecosystem"

# ── install ─────────────────────────────────────────────────────────────
test_start "install_reports_a_complete_roster"
ai_min cmd_ai_install
assert_equals 0 "$RC" "rc"
out_has "all tools already installed" "nothing to do"

test_start "installing_an_already_present_tool_is_a_no_op"
ai_min cmd_ai_install codex
assert_equals 0 "$RC" "rc"
out_has "already installed" "no-op"

test_start "installing_an_already_present_tool_by_roster_alias_is_a_no_op"
stub herdr-core
ai_min cmd_ai_install hc
assert_equals 0 "$RC" "hc resolves to installed herdr-core"
out_has "already installed" "hc reports already installed"
ai_min cmd_ai_install cl
assert_equals 0 "$RC" "cl resolves to installed claude"
out_has "already installed" "cl reports already installed"
rm -f "$BIN/herdr-core"

test_start "installing_a_missing_tool_by_roster_alias_resolves_its_installer"
rm -f "$BIN/cn"
ai_min cmd_ai_install continue
assert_equals 0 "$RC" "continue resolves to cn and installs via mise"
called "mise use -g npm:@continuedev/cli@1.5.47"
out_has "installed" "continue reports installed"
stub cn
rm -f "$BIN/herdr-core"
_test_install_hc_alias() {
  # shellcheck disable=SC2317
  install_hc_native() {
    printf 'install_hc_native %s\n' "$*" >>"$AI_CALLS"
    stub herdr-core
  }
  cmd_ai_install hc
}
ai_min _test_install_hc_alias
assert_equals 0 "$RC" "hc invokes install_hc_native for herdr-core"
called "install_hc_native herdr-core"
out_has "installed" "hc reports installed"
rm -f "$BIN/herdr-core"

test_start "a_missing_tool_is_installed_through_mise"
rm -f "$BIN/opencode"
ai_min cmd_ai_install opencode
assert_equals 0 "$RC" "rc"
called "mise use -g opencode@1.19.6"
out_has "installed" "success line"
stub opencode

test_start "a_tool_with_no_installer_mapping_is_skipped"
ai_min cmd_ai_install definitely-not-a-tool
assert_equals 1 "$RC" "rc: an explicit install that cannot happen is not a success"
out_has "no installer" "warning"

test_start "native_installers_are_preferred_for_the_tools_that_have_one"
# Routing, not the network: the native-installer tools map to their pinned
# installers, the rest to mise packages.
ai_min ai_install_method claude
out_has "native:install_claude_native" "claude uses its native installer"
ai_min ai_install_method kimi
out_has "native:install_kimi_native" "kimi uses its native installer"
ai_min ai_install_method codex
out_has "mise:codex" "codex installs through mise"

test_start "a_bulk_install_asks_first_and_installs_nothing_unattended"
rm -f "$BIN/claude" "$BIN/goose"
ai_min cmd_ai_install
assert_equals 0 "$RC" "rc"
out_has "nothing installed — rerun with --yes" "no consent, no install"
stub claude
stub goose

test_start "an_empty_roster_with_no_install_route_stops_early"
# Nothing on PATH: every tool is missing, and neither curl (native
# installers) nor a way to get mise exists, so nothing can be installed.
PATH="$NONE" ai cmd_ai_install --yes
assert_equals 1 "$RC" "rc"
out_has "curl" "the missing native-installer prerequisite is named"
out_has "mise" "the missing mise prerequisite is named"

# ── cost ────────────────────────────────────────────────────────────────
# dot ai delegate is retired onto start --bg and wait: test_ai_runtime.sh.
# dot ai cost show is the cockpit binary's cost report (dot-ai cost).
test_start "cost_without_the_cockpit_binary_says_how_to_build_it"
ai_min cmd_ai_cost
assert_equals 1 "$RC" "rc"
err_has "dot-ai" "names the binary"
err_has "needs the program dot-ai: not installed; " "and how to get it"

test_start "cost_runs_the_cost_report_with_its_flags"
stub dot-ai
ai cmd_ai_cost --by day --days 7 --json
assert_equals 0 "$RC" "rc"
called "dot-ai cost --by day --days 7 --json"
rm -f "$BIN/dot-ai"

test_start "deprecation_notice_names_the_new_command"
ai _ai_deprecated "dot ai chat"
assert_equals 0 "$RC" "rc"
err_has "use: dot ai chat" "hint"

# ── corral / mcp / draft / eco ecosystem commands ────────────────────────
stub corralctl
stub passmcp
stub passmcp-graph
stub draft
stub dot-ai

test_start "corral_dispatches_status_doctor_sync_mcp_and_custom"
ai cmd_ai_corral
assert_equals 0 "$RC" "rc"
called "corralctl status $HOME/Code"
ai cmd_ai_corral doctor /tmp/code
called "corralctl doctor /tmp/code --refresh-tags"
ai cmd_ai_corral sync myorg
called "corralctl myorg -c 8"
ai cmd_ai_corral mcp --stdio
called "corralctl mcp --stdio"
ai cmd_ai_corral list
called "corralctl list"
rm -f "$BIN/corralctl"
ai_min cmd_ai_corral
assert_equals 1 "$RC" "missing corralctl exits 1"
out_has "not installed" "missing corralctl warning"
stub corralctl

test_start "mcp_dispatches_check_graph_and_rejects_unknown"
ai cmd_ai_mcp check https://mcp.example.com
assert_equals 0 "$RC" "rc"
called "passmcp check https://mcp.example.com"
ai cmd_ai_mcp graph --json
assert_equals 0 "$RC" "rc"
called "passmcp-graph --json"
ai cmd_ai_mcp bogus
assert_equals 64 "$RC" "unknown mcp subcommand is wrong usage"
err_has "dot ai mcp" "mcp usage shown"
rm -f "$BIN/passmcp" "$BIN/passmcp-graph"
ai_min cmd_ai_mcp check
assert_equals 1 "$RC" "missing passmcp exits 1"
ai_min cmd_ai_mcp graph
assert_equals 1 "$RC" "missing passmcp-graph exits 1"
stub passmcp
stub passmcp-graph

test_start "draft_dispatches_standard_and_green_split_stage"
ai cmd_ai_draft
assert_equals 64 "$RC" "empty draft args are wrong usage"
err_has "dot ai draft [--green]" "draft usage"
ai cmd_ai_draft "topic.md"
assert_equals 0 "$RC" "rc"
called "draft topic.md"
ai cmd_ai_draft --green "green-topic.md"
assert_equals 0 "$RC" "rc"
called "draft --extract-engine ollama --write-engine claude --second-gate green-topic.md"
rm -f "$BIN/draft"
ai_min cmd_ai_draft "topic.md"
assert_equals 1 "$RC" "missing draft exits 1"
stub draft

test_start "eco_prints_the_check_of_the_tools"
ai cmd_ai_eco --snapshot
assert_equals 0 "$RC" "rc"
out_has "AI Ecosystem & Green Compute" "its header"
if grep -qE "^dot-ai( |$)" "$AI_CALLS" 2>/dev/null; then seen=yes; else seen=no; fi
assert_equals no "$seen" "and it starts no screen"

test_start "watch_runs_the_cockpit_binary_or_says_how_to_build_it"
ai cmd_ai_agent_status --watch
assert_equals 0 "$RC" "with the binary it exits as the binary does"
called "dot-ai watch"
rm -f "$BIN/dot-ai"
ai_min cmd_ai_agent_status --watch
assert_equals 1 "$RC" "without the binary it exits 1"
err_has "needs the program dot-ai: not installed; " "and says how to get it"
stub dot-ai

test_start "status_lists_live_sessions_from_the_state_files"
SD="$DOTFILES_COV_TMPDIR/state/dot/cli/agents/codex"
mkdir -p "$SD"
printf '{"schema":"cli/agent-event.v1","time":"%s","agent":"codex","session":"lib-1","state":"idle","event":"Stop","cwd":"/p"}\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >"$SD/lib-1.json"
XDG_STATE_HOME="$DOTFILES_COV_TMPDIR/state" ai cmd_ai_agent_status --json
assert_equals 0 "$RC" "rc"
out_has '"session":"lib-1"' "the live record is printed"

test_start "the_screen_as_json_is_the_list_of_the_live_sessions"
XDG_STATE_HOME="$DOTFILES_COV_TMPDIR/state" ai _ai_cockpit --json
assert_equals 0 "$RC" "rc"
out_has '"session":"lib-1"' "no screen opens, the same record is printed"

test_start "status_shows_each_sessions_cost"
cat >"$BIN/dot-ai" <<STUB
#!$REAL_BASH
printf 'dot-ai %s\\n' "\$*" >>"\$AI_CALLS"
printf 'codex/lib-1\\t1.5\\n'
STUB
chmod +x "$BIN/dot-ai"
XDG_STATE_HOME="$DOTFILES_COV_TMPDIR/state" ai cmd_ai_agent_status
assert_equals 0 "$RC" "rc"
called "dot-ai cost --by session --tsv"
out_has '$1.50' "the session's cost"
rm -f "$BIN/dot-ai"

# ── dot ai check: whether an agent could start ─────────────────────────────
# sandbox_row WORKS [KNOB]: the row, where the sandbox's own program works or
# not, and with Ubuntu's AppArmor knob at KNOB.
sandbox_row() {
  printf '#!/bin/sh\n%s\n' "$1" | tee "$BIN/bwrap" >"$BIN/sandbox-exec"
  chmod +x "${BIN:?}/bwrap" "${BIN:?}/sandbox-exec"
  printf '%s\n' "${2:-0}" >"$DOTFILES_COV_TMPDIR/knob"
  _SBX_USERNS="$DOTFILES_COV_TMPDIR/knob"
  _ai_doctor_sandbox
}
test_start "ai_check_says_whether_the_sandbox_works"
DOT_AGENT_SANDBOX=on ai sandbox_row 'exit 0'
out_has "works here"
DOT_AGENT_SANDBOX=on ai sandbox_row 'echo "no user namespaces" >&2; exit 1'
assert_true "grep -q 'agents do not start: .*no user namespaces' '$OUTF' '$ERRF'" "it gives the reason"
DOT_AGENT_SANDBOX=on ai sandbox_row 'echo "no user namespaces" >&2; exit 1' 1
assert_true "grep -q 'agents do not start: Ubuntu keeps bwrap .*docs/AI.md#ubuntu' '$OUTF' '$ERRF'" "or on Ubuntu what to do"
DOT_AGENT_SANDBOX=off ai sandbox_row 'exit 1'
out_has "turned off"
rm -f "${BIN:?}/bwrap" "${BIN:?}/sandbox-exec"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
