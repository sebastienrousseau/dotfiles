#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# dot-ai-proxy with a server that starts: start, status, restart and stop of
# one process, the refusal to listen beyond this machine without a key, and
# what `local` prints. The server is a `sleep`, and curl answers from here.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-proxy.XXXXXX")"
PID_FILE="$WORK/.local/state/dot/ai/serve/serve.pid"
# stop_server: whatever a failed case left running.
stop_server() {
  local pid
  pid="$(cat "$PID_FILE" 2>/dev/null)" && [[ "$pid" -gt 1 ]] && kill "$pid" 2>/dev/null
}
trap 'stop_server; rm -rf "${WORK:?}"' EXIT
export HOME="$WORK" NO_COLOR=1 DOT_AI_PORT=59998 ANTHROPIC_API_KEY=not-a-key
unset DOT_AI_HOST DOT_AI_API_KEY DOT_AI_SERVE_BIN ANTHROPIC_BASE_URL DOT_AI_GATEWAY_SUBSCRIPTION
URL=http://127.0.0.1:59998

mkdir -p "$WORK/bin"
cat >"$WORK/bin/dot-ai-serve" <<'EOF'
#!/bin/sh
[ "${1:-}" = --check ] && exit 0
echo "listening on $DOT_AI_HOST:$DOT_AI_PORT"
exec sleep 60
EOF
cat >"$WORK/bin/curl" <<'EOF'
#!/bin/sh
# Healthy once the server has written its first line.
[ -s "$HOME/.local/state/dot/ai/serve/serve.log" ] || exit 7
echo '{"status":"ok","engine":"claude","auth":"key","claude":"ready"}'
EOF
printf '#!/bin/sh\nexit 0\n' >"$WORK/bin/claude"
chmod +x "${WORK:?}/bin/dot-ai-serve" "${WORK:?}/bin/curl" "${WORK:?}/bin/claude"

# proxy ARGS...: its exit status and output, in GOT.
proxy() {
  local rc=0
  PATH="$WORK/bin:$PATH" "$BASH" "$REPO_ROOT/defaults/dot_local/bin/executable_dot-ai-proxy" "$@" \
    >"$WORK/out" 2>&1 </dev/null || rc=$?
  GOT="$rc $(cat "$WORK/out")"
}
pid() { cat "$PID_FILE" 2>/dev/null; }

test_start "ai_proxy_logs"
proxy logs
assert_equals "0   • No log yet at $WORK/.local/state/dot/ai/serve/serve.log" "$GOT" "none before the first start"
proxy start
proxy logs
assert_equals "0 listening on 127.0.0.1:59998" "$GOT" "then what the server printed"
proxy stop

test_start "ai_proxy_start"
proxy start
FIRST="$(pid)"
assert_equals "0   ✓ Proxy started (pid $FIRST) at $URL
  • Point any tool at it, or run: dot-ai-proxy local on" "$GOT" "it reports the server"
assert_true "kill -0 '$FIRST'" "which runs"
proxy start
assert_equals "0   ✓ Proxy already running (pid $FIRST) at $URL" "$GOT" "a second start starts nothing"
assert_equals "$FIRST" "$(pid)" "and keeps its pid"

test_start "ai_proxy_status"
for command in "status" ""; do
  proxy ${command:+"$command"}
  assert_contains "0   ✓ process: running (pid $FIRST) at $URL" "$GOT" "'$command' names the process"
  if command -v jq >/dev/null 2>&1; then
    assert_contains "  • health: ok  engine=claude  auth=key  claude=ready" "$GOT" "and its health"
  fi
done

test_start "ai_proxy_restart"
proxy restart
SECOND="$(pid)"
assert_contains "Stopped proxy (pid $FIRST)" "$GOT" "it stops the one"
assert_contains "Proxy started (pid $SECOND)" "$GOT" "and starts another"
assert_false "kill -0 '$FIRST' 2>/dev/null" "the first is gone"
assert_true "kill -0 '$SECOND'" "the second runs"

test_start "ai_proxy_stop"
proxy stop
assert_equals "0   ✓ Stopped proxy (pid $SECOND)" "$GOT" "it stops it"
assert_false "kill -0 '$SECOND' 2>/dev/null" "for good"
proxy stop
assert_equals "0   • Proxy not running" "$GOT" "a second stop is no error"

test_start "ai_proxy_listens_beyond_this_machine_only_with_a_key"
DOT_AI_HOST=0.0.0.0 proxy start
assert_equals "1   ✗ Refusing to bind to '0.0.0.0' without DOT_AI_API_KEY." "${GOT%%$'\n'*}" "no key, no server"
assert_equals "" "$(pid)" "none was started"
DOT_AI_HOST=0.0.0.0 DOT_AI_API_KEY=k proxy start
assert_contains "Binding off-loopback (0.0.0.0)" "$GOT" "with one it warns"
assert_contains "Proxy started (pid $(pid)) at http://0.0.0.0:59998" "$GOT" "and starts"
proxy stop
for host in localhost ::1; do
  DOT_AI_HOST="$host" proxy start
  assert_contains "0   ✓ Proxy started" "$GOT" "$host needs no key"
  proxy stop
done

test_start "ai_proxy_local"
ENV_FILE="$WORK/.config/dotfiles/ai-local.env"
for command in "" status; do
  proxy local ${command:+"$command"}
  assert_equals "0   • local routing: OFF" "$GOT" "'$command' says it is off"
done
proxy local on
assert_equals "0" "${GOT%% *}" "on: $GOT"
ANTHROPIC_BASE_URL="$URL" proxy local status
assert_equals "0   ✓ local routing: ON  (AI tools -> $URL)
  • env file: $ENV_FILE
  • this shell: ANTHROPIC_BASE_URL=$URL" "$GOT" "status names the file and what this shell uses"
proxy local off
assert_equals "0   ✓ Routing OFF" "$GOT" "off"
assert_file_not_exists "$ENV_FILE" "removes it"
proxy local sideways
assert_equals "1   ✗ Usage: dot-ai-proxy local <on|off|status>" "$GOT" "anything else is refused"

test_start "ai_proxy_usage"
USAGE="Usage: dot-ai-proxy <start|stop|restart|status|logs|setup>"
for option in -h --help help; do
  proxy "$option"
  assert_equals "0 $USAGE" "${GOT%%$'\n'*}" "$option"
done
proxy sideways
assert_contains "1   ✗ Unknown subcommand: sideways
$USAGE" "$GOT" "an unknown subcommand exits 1 and shows it"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
