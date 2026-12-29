#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-needs: go
# shellcheck disable=SC1090,SC1091,SC2317,SC2329
# proofs/Dotfiles/Policy.lean (with Glob.lean and Segments.lean) says what an
# AI agent may do under a policy. Here dot-policy, built from the source the
# dotfiles deploy, and the hook that calls it decide.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-policy.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
BIN="$WORK/dot-policy" POLICY="$WORK/policy.toml"
test_start "dot_policy_builds"
if ! command -v go >/dev/null 2>&1; then
  test_skip "go is not installed"
  print_summary
  exit 0
fi
(cd "$REPO_ROOT/defaults/dot_local/share/dot-policy" && GOFLAGS=-mod=mod go build -o "$BIN" .) >"$WORK/build" 2>&1
assert_equals "0" "$?" "from the deployed source: $(<"$WORK/build")"
export HOME=/h XDG_CONFIG_HOME="$WORK/config" AGENT_STATE_FILE="$WORK/none"
unset DOT_AI_POLICY DOT_AGENT_PROFILE

# said: the kind of a verdict, from what dot-policy prints on stdin.
said() {
  local text
  text="$(cat)"
  case "$text" in
    "") echo allow ;;
    *"cannot be checked"*) echo "cannot be checked" ;;
    *"a search of "*" would reach "*) echo "search is denied" ;;
    *"outside the allowed paths"*) echo "path is outside" ;;
    *"): "*" is denied"*) text="${text#*): }" && echo "${text%% *} is denied" ;;
    *"): "*" is not allowed"*) text="${text#*): }" && echo "${text%% *} is not allowed" ;;
    *) echo "$text" ;;
  esac
}

decide_row() {
  printf 'schema = "ai-policy.v1"\ndefault_mode = "m"\n[mode.m]\n%s\n' "${1//; /$'\n'}" >"$POLICY"
  printf '%s\t%s\t%s\n' "$1" "$2" "$(printf '%s' "$2" | "$BIN" check --policy "$POLICY" | said)"
}
test_start "a_call_is_decided_as_the_model_says"
proof_replay policy decide_row

READ='{"tool_name":"Read","tool_input":{"file_path":"/w/a"},"cwd":"/w"}'
RUN='{"tool_name":"Bash","tool_input":{"command":"ls"},"cwd":"/w"}'
ln -s "$WORK/gone.env" "$WORK/link"
closed_row() {
  local call answer=deny mode=(--mode "$2") kept="$WORK/none"
  rm -f "${POLICY:?}"
  # The mode is asked for by name, but for a mode file that leads nowhere.
  [[ "$2" != unreadable ]] || { mode=() && kept="$WORK/link"; }
  case "$1" in
    unreachable) ln -s "$WORK/gone.toml" "$POLICY" ;;
    broken) echo 'schema = "other"' >"$POLICY" ;;
    valid)
      cat >"$POLICY" <<'EOF'
schema = "ai-policy.v1"
default_mode = "ask"
[mode.ask]
tools = ["read"]
[mode.free]
tools = ["*"]
[agent.codex.mode.free]
tools_deny = ["shell"]
[agent.codex.mode.ask]
tools = []
EOF
      ;;
  esac
  case "$4" in read) call="$READ" ;; shell) call="$RUN" ;; *) call='{"tool' ;; esac
  [[ -n "$(printf '%s' "$call" | AGENT_STATE_FILE="$kept" "$BIN" check --policy "$POLICY" ${mode[@]+"${mode[@]}"} --agent "$3")" ]] || answer=allow
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$answer"
}
test_start "it_fails_closed_where_the_model_does"
proof_replay policy-closed closed_row

# The hook, with a dot-policy that answers what the row says, by the file it
# is given.
cat >"$WORK/fake" <<'EOF'
#!/usr/bin/env bash
answer="$RUNS"
[[ " $* " != *" --mode floor "* ]] || answer="$FLOOR"
case "$answer" in deny) echo '{"denied":1}' ;; fails) exit 1 ;; esac
EOF
chmod +x "$WORK/fake"
hook_row() {
  local answer=deny asked="$2" bin="$WORK/fake"
  rm -f "${POLICY:?}"
  case "$1" in
    none) asked="$3" ;;
    there) : >"$POLICY" ;;
    unreachable) ln -s "$WORK/gone.toml" "$POLICY" ;;
  esac
  [[ "$asked" != missing ]] || bin="$WORK/no-dot-policy"
  : >"$WORK/floor"
  [[ -n "$(printf '%s' "$RUN" | RUNS="$2" FLOOR="$3" DOT_POLICY_BIN="$bin" DOT_AI_POLICY="$POLICY" \
    DOT_AI_POLICY_FLOOR="$WORK/floor" bash "$REPO_ROOT/plugins/cli/libexec/hook-check.sh")" ]] || answer=allow
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$answer"
}
test_start "the_hook_allows_only_what_the_model_does"
proof_replay policy-hook hook_row

request_row() {
  local rc=0 models=""
  [[ -z "$1" ]] || models="\"${1// /\", \"}\""
  printf 'schema = "ai-policy.v1"\ndefault_mode = "m"\n[mode.m]\ntools = ["*"]\n[gateway]\nmodels = [%s]\nmax_input_tokens = %s\n' \
    "$models" "$2" >"$POLICY"
  "$BIN" gateway --policy "$POLICY" --model "$3" --input-tokens "$4" >/dev/null || rc=$?
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$rc"
}
test_start "the_gateway_lets_through_what_the_model_does"
proof_replay policy-gateway request_row

# dollars CENTS
dollars() { printf '%d.%02d' "$(($1 / 100))" "$(($1 % 100))"; }
cat >"$WORK/spend" <<'EOF'
#!/usr/bin/env bash
[[ -n "$TODAY" ]] || exit 1
printf 'today\t%s\nsession\t%s\n' "$TODAY" "$SESSION"
[[ "$UNPRICED" == 0 ]] || printf 'unpriced\t%s\n' "$UNPRICED"
EOF
chmod +x "$WORK/spend"
budget_row() {
  local out answer=pass today="" session=""
  printf 'schema = "ai-policy.v1"\ndefault_mode = "m"\n[mode.m]\ntools = ["*"]\n[budget]\ndaily_usd = %s\nsession_usd = %s\n' \
    "$(dollars "$1")" "$(dollars "$2")" >"$POLICY"
  [[ "$3" == - ]] || today="$(dollars "$3")" session="$(dollars "$4")"
  out="$(printf '{"hook_event_name":"UserPromptSubmit","session_id":"s"}' | TODAY="$today" SESSION="$session" UNPRICED="$5" \
    DOT_AI_TUI_BIN="$WORK/spend" "$BIN" check --policy "$POLICY")"
  case "$out" in *'"block"'*) answer=block ;; *systemMessage*) answer=warn ;; ?*) answer="$out" ;; esac
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$answer"
}
test_start "a_budget_warns_and_blocks_where_the_model_does"
proof_replay policy-budget budget_row

print_summary
