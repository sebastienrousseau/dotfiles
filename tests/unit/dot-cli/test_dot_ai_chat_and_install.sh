#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# `dot ai chat`, `dot ai install` and `dot ai serve`.
#
# These three route through plugins/ai/libexec/ai/ai-commands.sh, and each ends in an exec
# or an installer — so no suite had run them: chat would replace the test
# process with a real CLI, install would reach for mise, serve would start a
# proxy. Every one of those is a stub here, on a PATH that carries nothing
# else, against the fixture source tree.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/ai_pins.sh"
CODEX_PIN="$(ai_tool_pin codex)"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

cov_setup_sandbox
trap cov_teardown_sandbox EXIT

FX="$(dot_fixture_new ai-chat)"
mkdir -p "$FX/home" "$FX/stubs" "$FX/defaults/dot_local/bin"
echo defaults >"$FX/.chezmoiroot"
ln -sf "$REPO_ROOT/defaults/.chezmoidata.toml" "$FX/defaults/"
dot_fixture_basebin "$FX/basebin"
DOT_FIXTURE_HOME="$FX/home"

ai_run() {
  DOT_FIXTURE_PATH="$FX/stubs:$FX/basebin" dot_fixture_run "$FX" ai "$@"
}

# ── 1. chat resolves a tool's short name to its binary ─────────────────────
test_start "ai_chat_reports_an_uninstalled_tool"
ai_run ai chat cl
assert_equals "1" "$DOT_FIXTURE_RC" "chatting to a missing tool should exit 1"
assert_contains "not installed" "$DOT_FIXTURE_OUT" "the failure should say so"

test_start "ai_chat_execs_the_resolved_binary"
dot_fixture_stub "$FX/stubs" claude 0
ai_run ai chat cl
assert_equals "0" "$DOT_FIXTURE_RC" "an installed tool should be launched"
assert_contains "claude" "$DOT_FIXTURE_OUT" \
  "the short name 'cl' should resolve to the claude binary"

test_start "ai_chat_opens_the_repository_s_session"
printf '#!/bin/sh\necho "tmux $*"\n[ "$1" != has-session ]\n' >"$FX/stubs/tmux"
printf '#!/bin/sh\necho "an older helper"\n' >"$FX/stubs/dot-agent-session"
chmod +x "${FX:?}/stubs/tmux" "${FX:?}/stubs/dot-agent-session"
ln -sf "$REPO_ROOT/defaults/dot_local/bin/executable_dot-agent-session" "$FX/defaults/dot_local/bin/"
DOT_AGENT_FORCE_TTY=1 TMUX="" ai_run ai chat cl --continue
assert_contains "/claude --name" "$(grep 'tmux send-keys' <<<"$DOT_FIXTURE_OUT")" "with the agent"
assert_contains " --continue C-m" "$DOT_FIXTURE_OUT" "and its arguments"
assert_not_contains "an older helper" "$DOT_FIXTURE_OUT" "by the helper that came with this dot"
rm "${FX:?}/stubs/dot-agent-session" "${FX:?}/stubs/tmux"

# cursor-agent is not offered (its installer runs an unverified binary,
# docs/AI.md): even installed, `cursor` is not a tool dot ai launches.
test_start "ai_chat_does_not_offer_cursor"
dot_fixture_stub "$FX/stubs" cursor-agent 0
ai_run ai chat cursor
assert_not_equals "0" "$DOT_FIXTURE_RC" "cursor is not a tool dot ai knows"
assert_output_not_contains "cursor-agent" "printf '%s' \"\$DOT_FIXTURE_OUT\""

# ── 2. install survives a failing package manager ──────────────────────────
test_start "ai_install_continues_past_a_failed_install"
dot_fixture_stub "$FX/stubs" mise 1
ai_run ai install codex
assert_contains "install failed" "$DOT_FIXTURE_OUT" \
  "a failing install should be reported without aborting the run"
assert_equals "1" "$DOT_FIXTURE_RC" "a failed install must not end in success"
assert_contains "1 tool(s) not installed" "$DOT_FIXTURE_OUT" "the failure count is reported"

test_start "ai_install_of_all_asks_first"
for set in "" all; do
  # shellcheck disable=SC2086 # no argument when it is empty
  ai_run ai install $set
  assert_equals "0" "$DOT_FIXTURE_RC" "install ${set:-}: no answer is a no"
  assert_contains "nothing installed" "$DOT_FIXTURE_OUT" "and it says so"
done

# The tools with an installer of their own need no mise, so a fresh setup
# installs them while mise works.
test_start "ai_install_native_leaves_mise_s_tools_alone"
rm -f "$FX/stubs/claude"
ai_run ai install native --yes
assert_equals "1" "$DOT_FIXTURE_RC" "they need curl, which is not here"
assert_contains "native installers" "$DOT_FIXTURE_OUT" "and it says so"
assert_not_contains "mise" "$DOT_FIXTURE_OUT" "nothing goes through mise"
# Where each installer puts its tool; not on this PATH, as in the shell that
# has just run the installers.
mkdir -p "$FX/home/.local/bin" "$FX/home/.kimi-code/bin"
for t in claude goose amp perplexity agy hc herdr-core; do dot_fixture_stub "$FX/home/.local/bin" "$t" 0; done
dot_fixture_stub "$FX/home/.kimi-code/bin" kimi 0
ai_run ai install native --yes
assert_equals "0" "$DOT_FIXTURE_RC" "nothing is left to install"
assert_contains "already installed" "$DOT_FIXTURE_OUT" "a tool off this PATH is not installed twice"
rm -rf "${FX:?}/home/.local/bin" "${FX:?}/home/.kimi-code"

# Kimi's server once never answered, and the setup waited two minutes.
test_start "ai_install_native_does_not_wait_for_a_dead_server"
printf '#!/bin/sh\ncat "$CURL_HOME/.curlrc" >"%s/limits"\nexit 28\n' "$FX" >"$FX/stubs/curl"
chmod +x "$FX/stubs/curl"
[[ -e "$FX/security" ]] || ln -s "$REPO_ROOT/security" "$FX/security"
printf 'proxy = "http://proxy.test:3128"\n' >"$FX/home/.curlrc"
CURL_HOME="$FX/home" ai_run ai install kimi --yes
assert_equals "1" "$DOT_FIXTURE_RC" "an installer that cannot be fetched is a failure"
assert_contains "connect-timeout = 10" "$(cat "$FX/limits")" "curl gives up on a server that does not answer"
assert_contains "speed-time = 20" "$(cat "$FX/limits")" "and on a download that stalls"
assert_equals 'proxy = "http://proxy.test:3128"' "$(tail -1 "$FX/limits")" "the user's own settings come last, and win"
rm -f "$FX/stubs/curl" "$FX/home/.curlrc"
dot_fixture_stub "$FX/stubs" claude 0

test_start "ai_install_reports_a_missing_package_manager"
rm -f "$FX/stubs/mise"
ai_run ai install codex
assert_contains "not installed" "$DOT_FIXTURE_OUT" \
  "with no mise at all the missing prerequisite should be named"
assert_contains "mise" "$DOT_FIXTURE_OUT" "the prerequisite is mise"
assert_equals "1" "$DOT_FIXTURE_RC" "nothing could be installed"

test_start "ai_install_yes_installs_mise_then_the_tool"
# --yes consents to the prerequisite: mise comes from Homebrew, then the tool.
# The brew stub "installs" mise by copying a logging mise stub into place.
cat >"$FX/mise-stub" <<'EOF'
#!/usr/bin/env bash
printf 'mise %s\n' "$*" >>"$MISE_LOG"
EOF
cat >"$FX/stubs/brew" <<'EOF'
#!/usr/bin/env bash
printf 'brew %s\n' "$*" >>"$BREW_LOG"
cp "$MISE_STUB" "$STUB_DIR/mise" && chmod +x "$STUB_DIR/mise"
EOF
chmod +x "$FX/stubs/brew"
export BREW_LOG="$FX/brew.log" MISE_LOG="$FX/mise.log" MISE_STUB="$FX/mise-stub" STUB_DIR="$FX/stubs"
ai_run ai install codex --yes
assert_contains "brew install mise" "$(cat "$FX/brew.log" 2>/dev/null)" "mise is installed with consent"
assert_contains "mise use -g codex@$CODEX_PIN" "$(cat "$FX/mise.log" 2>/dev/null)" \
  "then the tool installs through it"
assert_equals "0" "$DOT_FIXTURE_RC" "the install succeeds"
rm -f "$FX/stubs/brew" "$FX/stubs/mise"
unset BREW_LOG MISE_LOG MISE_STUB STUB_DIR

# ── 3. serve delegates to the proxy ────────────────────────────────────────
test_start "ai_serve_requires_the_proxy"
ai_run ai serve
assert_equals "1" "$DOT_FIXTURE_RC" "serve without the proxy should exit 1"
assert_contains "dot-ai-proxy" "$DOT_FIXTURE_OUT" "the failure should name it"

test_start "ai_serve_hands_over_to_the_proxy"
dot_fixture_stub "$FX/stubs" dot-ai-proxy 0
ai_run ai serve status
assert_equals "0" "$DOT_FIXTURE_RC" "serve status should exit 0"
assert_contains "dot-ai-proxy status" "$DOT_FIXTURE_OUT" \
  "the subcommand should be passed through to the proxy"

print_summary
