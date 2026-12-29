#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# Behavioural coverage for the install / launcher / bridge branches of
# plugins/ai/libexec/ai.sh that test_ai_exhaustive.sh does not reach:
# the "missing providers" flow behind `dot ai tools` (gum "Install all",
# "Choose which to install", pick-nothing, no-gum tips), the launcher
# tip without gum, the run log hook, the bridge's --help / bad --style /
# cursor alias (no longer offered), the interactive-install prompts (gum confirm, plain read,
# mise failure, no mise) and the deprecated verbs (local, ai-query,
# tools install). Everything runs against sandboxed shims — no AI CLI,
# mise, gum or network call ever leaves the sandbox.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/ai_pins.sh"
CODEX_PIN="$(ai_tool_pin codex)"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

# Keep bash xtrace flowing to the coverage runner's trace stream even
# when a probe below captures `2>&1`.
exec 21>&2
export BASH_XTRACEFD=21

AI_SCRIPT="$REPO_ROOT/plugins/ai/libexec/ai.sh"
REAL_PYTHON="$(command -v python3)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

MB="$DOTFILES_COV_TMPDIR/bin"
REAL_BASH="$(command -v bash)"
REAL_JQ="$(command -v jq || true)"
ln -sf "$REAL_BASH" "$MB/bash"
[[ -n "$REAL_JQ" ]] && ln -sf "$REAL_JQ" "$MB/jq"

# Separate shim dirs so each scenario composes exactly the PATH it needs.
TOOLS="$DOTFILES_COV_TMPDIR/tools" # AI CLIs
MISE="$DOTFILES_COV_TMPDIR/mise"   # mise
GUM="$DOTFILES_COV_TMPDIR/gum"     # gum
mkdir -p "$TOOLS" "$MISE" "$GUM"
CALLS="$DOTFILES_COV_TMPDIR/calls.log"

# The sandbox bin dir ships its own `mise` shim, so "mise unavailable"
# needs a PATH that mirrors it minus that one entry.
NOMISE="$DOTFILES_COV_TMPDIR/nomise"
mkdir -p "$NOMISE"
for _b in "$MB"/*; do
  [[ "$(basename "$_b")" == "mise" ]] && continue
  ln -sf "$_b" "$NOMISE/$(basename "$_b")"
done

mk_tool() {
  printf '#!/usr/bin/env bash\ncat >/dev/null 2>&1 || true\necho "%s-ran"\nexit 0\n' "$1" >"$TOOLS/$1"
  chmod +x "$TOOLS/$1"
}

# mise: records every call; fails for the package named in MISE_FAIL_PKG.
cat >"$MISE/mise" <<'SHIM'
#!/usr/bin/env bash
printf 'mise %s\n' "$*" >>"${AI_TEST_CALLS:?}"
if [[ -n "${MISE_FAIL_PKG:-}" && "$*" == *"$MISE_FAIL_PKG"* ]]; then
  echo "mise: install failed" >&2
  exit 1
fi
exit 0
SHIM
chmod +x "$MISE/mise"

# gum: answers by --header so each prompt can be steered from the test.
#   GUM_MISSING   → answer to "Missing AI providers — install via mise?";
#                   Enter takes the first choice, as gum does
#   GUM_PICK      → newline-separated answer to "Select providers to install"
#   GUM_LAUNCH    → answer to "Select an AI CLI"
#   GUM_CONFIRM   → exit code for `gum confirm`
cat >"$GUM/gum" <<'SHIM'
#!/usr/bin/env bash
cmd="${1:-}"
shift || true
header=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --header) header="$2"; shift 2 ;;
    --) shift; break ;;
    *) shift ;;
  esac
done
case "$cmd" in
  choose)
    IFS= read -r first
    cat >/dev/null
    [[ "${GUM_MISSING:-}" != Enter ]] || GUM_MISSING="$first" # the cursor is on it
    case "$header" in
      *"Missing AI providers"*) [[ -n "${GUM_MISSING:-}" ]] && printf '%s\n' "$GUM_MISSING" ;;
      *"Select providers"*) [[ -n "${GUM_PICK:-}" ]] && printf '%b\n' "$GUM_PICK" || exit 1 ;;
      *"Select an AI CLI"*) [[ -n "${GUM_LAUNCH:-}" ]] && printf '%s\n' "$GUM_LAUNCH" ;;
    esac
    ;;
  confirm) exit "${GUM_CONFIRM:-0}" ;;
  spin) "$@"; exit $? ;;
  style | format | join) printf '%s\n' "$*" ;;
  *) : ;;
esac
exit 0
SHIM
chmod +x "$GUM/gum"

# Run-log hook picked up by _ai_log_run.
mkdir -p "$HOME/.local/bin"
cat >"$HOME/.local/bin/dot-ai-log" <<'SHIM'
#!/usr/bin/env bash
printf 'ai-log %s\n' "$*" >>"${AI_TEST_CALLS:?}"
SHIM
chmod +x "$HOME/.local/bin/dot-ai-log"

export AI_TEST_CALLS="$CALLS"
# The pickers would block on a real terminal prompt, and the tools these
# cases stub as present or missing must not come from the host instead.
SYS="$(host_path_without "$DOTFILES_COV_TMPDIR/sys" gum fzf dot-ui mise agy aider amp claude codex copilot crush cursor-agent gemini goose ollama opencode qwen sgpt)"
BASE_PATH="$MB:$SYS"
CACHE="$HOME/.cache/dotfiles/ai/status.tsv"

# run_ai <PATH> <args…> — sets OUT / RC; status cache is cleared first so
# every scenario probes the tools visible on its own PATH.
run_ai() {
  local p="$1"
  shift
  rm -f "$CACHE"
  : >"$CALLS"
  set +e
  if [[ "${AI_TEST_TTY:-0}" == "1" ]]; then
    OUT="$(
      # env -u CI: a simulated person at a terminal; under CI=true the
      # consent rule (rightly) treats nobody as there to ask.
      env -u CI PATH="$p" "$REAL_PYTHON" - "$REAL_BASH" "$AI_SCRIPT" "$@" <<'PYTTY'
import errno
import os
import pty
import sys

pid, fd = pty.fork()
if pid == 0:
    os.execv(sys.argv[1], sys.argv[1:])
# Typed answers (AI_TTY_INPUT) wait in the terminal input queue until a
# prompt reads them, the way a person answers.
if os.environ.get("AI_TTY_INPUT"):
    os.write(fd, os.environ["AI_TTY_INPUT"].encode())
while True:
    try:
        data = os.read(fd, 65536)
    except OSError as exc:
        if exc.errno == errno.EIO:
            break
        raise
    if not data:
        break
    sys.stdout.buffer.write(data.replace(b"\r\n", b"\n"))
os.close(fd)
_, status = os.waitpid(pid, 0)
sys.exit(os.waitstatus_to_exitcode(status))
PYTTY
    )"
  else
    OUT="$(PATH="$p" bash "$AI_SCRIPT" "$@" 2>&1 </dev/null)"
  fi
  RC=$?
  set -e
}

AI_TEST_TTY=1

# ── `dot ai tools`: missing providers, gum "Install all" ────────────
test_start "ai_tools_install_all_via_gum"
MISE_FAIL_PKG="pipx:aider-chat" GUM_MISSING="Install all" \
  run_ai "$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "install-all flow exits 0"
assert_contains "Run 'dot ai' again to see updated status" "$OUT" "install-all completes"
assert_contains "Codex CLI" "$OUT" "codex listed"
assert_file_contains "$CALLS" "mise use -g codex@$CODEX_PIN" "codex installed through mise"
assert_file_contains "$CALLS" "mise use -g pipx:aider-chat[uvx_args=--python 3.12]@0.86.2" "aider attempted through mise"
assert_contains "mise: install failed" "$OUT" "the failed mise install is reported"
assert_contains "Ollama" "$OUT" "and the run continues past it"
assert_contains "No AI CLIs installed" "$OUT" "nothing installed warning"
assert_file_not_exists "$CACHE" "status cache invalidated after installs"

# ── `dot ai tools`: gum "Choose which to install" with a selection ──
test_start "ai_tools_choose_which_via_gum"
GUM_MISSING="Choose which to install" GUM_PICK='Codex CLI\nOpenCode' \
  run_ai "$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "choose-which flow exits 0"
assert_file_contains "$CALLS" "codex@$CODEX_PIN" "picked codex installed"
assert_file_contains "$CALLS" "opencode@1.19.6" "picked opencode installed"
if grep -q 'aider' "$CALLS"; then
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: unpicked provider must not be installed"
else
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: unpicked provider not installed"
fi

# ── `dot ai tools`: gum "Choose which" but nothing picked ──────────
test_start "ai_tools_choose_nothing_via_gum"
GUM_MISSING="Choose which to install" GUM_PICK="" \
  run_ai "$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "empty pick exits 0"
if grep -q 'mise use' "$CALLS"; then
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: nothing should be installed"
else
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: nothing installed"
fi

test_start "ai_tools_enter_installs_nothing"
GUM_MISSING=Enter run_ai "$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "Enter exits 0"
assert_contains "Codex CLI" "$OUT" "the roster is listed"
assert_false "grep -q 'mise use' '$CALLS'" "and nothing is installed"

# ── `dot ai tools`: mise present, no gum → a plain yes/no ──────────
test_start "ai_tools_missing_without_gum_asks_and_respects_no"
AI_TTY_INPUT=$'n\n' run_ai "$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "declining exits 0"
assert_contains "missing AI tool(s)? [y/N]" "$OUT" "a plain yes/no is asked"
assert_false "grep -q 'mise use' '$CALLS'" "no means nothing installs"

test_start "ai_tools_missing_without_gum_yes_installs"
AI_TTY_INPUT=$'y\n' run_ai "$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "consenting exits 0"
assert_file_contains "$CALLS" "mise use -g codex@$CODEX_PIN" "yes installs the missing tools"

# ── `dot ai tools`: gum's menu is drawn with symbols and arrows ─────
test_start "ai_tools_asks_a_screen_reader_in_words"
AI_TTY_INPUT=$'n\n' DOTFILES_ACCESSIBILITY=1 GUM_MISSING="Install all" run_ai "$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "declining exits 0"
assert_contains "missing AI tool(s)? [y/N]" "$OUT" "a plain yes/no is asked"
assert_false "grep -q 'mise use' '$CALLS'" "no means nothing installs"

# ── `dot ai tools`: something installed, no gum → launcher tip ─────
mk_tool claude
test_start "ai_tools_installed_without_gum"
# Other tools are still missing, so the install question comes first: no.
AI_TTY_INPUT=$'n\n' run_ai "$TOOLS:$BASE_PATH" ai tools
assert_equals 0 "$RC" "launcher tip exits 0"
assert_contains "Install gum for interactive launcher" "$OUT" "gum launcher tip"
assert_file_exists "$CACHE" "status cache written"
assert_file_contains "$CACHE" "claude" "cache lists the probed tool"

AI_TEST_TTY=0

test_start "ai_status_without_tty_never_installs_or_launches"
GUM_MISSING="Install all" GUM_LAUNCH="Claude Code" \
  run_ai "$TOOLS:$GUM:$MISE:$BASE_PATH" ai tools
assert_equals 0 "$RC" "non-interactive status exits successfully"
assert_contains "Claude Code" "$OUT" "status is still reported"
assert_false "grep -q 'mise use' '$CALLS'" "non-interactive status cannot install tools"
assert_false "[[ \"\$OUT\" == *'Select an AI CLI'* ]]" "no terminal picker is offered"
assert_false "[[ \"\$OUT\" == *'claude-ran'* ]]" "no agent is launched"

# ── `dot ai tools install <tool>` verb ─────────────────────────────
test_start "ai_tools_install_verb"
run_ai "$TOOLS:$MISE:$BASE_PATH" ai tools install codex
assert_file_contains "$CALLS" "codex@$CODEX_PIN" "tools install routes to cmd_ai_install"

# ── Bridge: run log hook fires after a one-shot ────────────────────
test_start "ai_bridge_logs_run"
run_ai "$TOOLS:$BASE_PATH" ai claude "hello there"
assert_equals 0 "$RC" "one-shot exits 0"
assert_contains "claude-ran" "$OUT" "claude invoked"
assert_file_contains "$CALLS" "ai-log claude" "run logged with provider"
assert_file_contains "$CALLS" " 0 " "run logged with exit code 0"

# ── Bridge: --help, bad --style, cursor alias, raw + style ─────────
test_start "ai_bridge_help"
run_ai "$TOOLS:$BASE_PATH" codex --help
assert_equals 0 "$RC" "bridge --help exits 0"
assert_contains "Usage: dot ai" "$OUT" "bridge usage shown"
assert_contains "Available styles:" "$OUT" "styles listed"

test_start "ai_bridge_missing_style"
run_ai "$TOOLS:$BASE_PATH" ai claude --style no-such-style "hi"
assert_equals 1 "$RC" "unknown style exits 1"
assert_contains "Pattern not found" "$OUT" "unknown style reported"

# cursor-agent is not offered (docs/AI.md): installed or not, the `cursor`
# alias no longer launches it.
mk_tool cursor-agent
test_start "ai_bridge_cursor_not_offered"
run_ai "$TOOLS:$BASE_PATH" cursor "hi"
assert_not_equals 0 "$RC" "cursor is not a tool dot ai knows"
assert_equals "" "$(grep -F cursor-agent-ran <<<"$OUT")" "cursor-agent does not run"

test_start "ai_bridge_raw_with_style"
DOT_AI_RAW=1 run_ai "$TOOLS:$BASE_PATH" ai claude --style architect "hi"
assert_equals 0 "$RC" "raw styled one-shot exits 0"
assert_contains "claude-ran" "$OUT" "claude invoked in raw mode"

# ── Bridge: tool missing → install prompts ─────────────────────────
test_start "ai_bridge_missing_tool_unattended_declines"
# No terminal and no --yes: nothing installs, and the command says how.
run_ai "$MISE:$BASE_PATH" ai codex "hi"
assert_equals 1 "$RC" "declined install exits 1"
assert_contains "not installed" "$OUT" "the missing tool is named"
assert_contains "dot ai install codex" "$OUT" "install hint"
assert_false "grep -q 'mise use' '$CALLS'" "nothing installs unattended"

test_start "ai_bridge_missing_tool_consent_installs"
DOTFILES_YES=1 run_ai "$GUM:$MISE:$BASE_PATH" ai codex "hi"
assert_file_contains "$CALLS" "mise use -g codex@$CODEX_PIN" "consent triggers the mise install"

test_start "ai_bridge_missing_tool_install_fails"
DOTFILES_YES=1 MISE_FAIL_PKG="codex" run_ai "$GUM:$MISE:$BASE_PATH" ai codex "hi"
assert_equals 1 "$RC" "failed install exits 1"
assert_contains "install failed" "$OUT" "failure reported"

test_start "ai_bridge_missing_tool_no_mise"
run_ai "$NOMISE:$SYS" ai codex "hi"
assert_equals 1 "$RC" "no mise exits 1"
assert_contains "dot ai install codex" "$OUT" "install hint"

test_start "ai_bridge_native_tool_is_not_blamed_on_mise"
# goose installs natively; the old message blamed a missing mise.
run_ai "$MISE:$BASE_PATH" ai goose "hi"
assert_equals 1 "$RC" "missing goose exits 1"
assert_contains "dot ai install goose" "$OUT" "the real install command"
# (grep via assert_output_not_contains: bash 3.2 cannot parse *'…'* nested
# inside a double-quoted [[ ]] string.)
assert_output_not_contains "mise not available" "printf '%s' \"\$OUT\""

# ── Old verbs (test_ai_old_words.sh has the hint that `dot` gives) ───────────────────────────────────────────────
test_start "ai_local_without_proxy_says_so"
run_ai "$BASE_PATH" ai local
assert_equals 1 "$RC" "ai local without dot-ai-proxy exits 1"
assert_contains "dot-ai-proxy" "$OUT" "and names what is missing"

test_start "ai_deprecated_ai_query"
run_ai "$TOOLS:$BASE_PATH" ai-query "2+2"
assert_contains "use: dot ai ask" "$OUT" "ai-query deprecation hint"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
