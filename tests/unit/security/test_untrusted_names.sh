#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Names chosen by somebody else stay names: a directory called
# "x#(command)" never runs the command when a tmux helper opens it, and a
# download server never picks which file is written. Real tmux (a private
# server) and real wget, in a sandbox HOME.
# shellcheck disable=SC1090,SC1091
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BIN="$REPO_ROOT/defaults/dot_local/bin"
SB="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/names.XXXXXX")" && pwd -P)"
HTTP_PID=""
cleanup() {
  [[ -z "$HTTP_PID" ]] || kill "$HTTP_PID" 2>/dev/null
  command -v tmux >/dev/null 2>&1 && tmux kill-server 2>/dev/null
  rm -rf "${SB:?}"
}
trap cleanup EXIT
export HOME="$SB/home" TMUX_TMPDIR="$SB/t" XDG_STATE_HOME="$SB/state" XDG_DATA_HOME="$SB/data"
unset TMUX TMUX_PANE
mkdir -p "$HOME" "$TMUX_TMPDIR"

# hostile NAME [QUOTE]: a directory whose name asks tmux to create ran-NAME in
# the sandbox HOME; QUOTE first closes a quoted string the name is put into.
hostile() {
  local dir="$SB/w/$1${2:-}#(cd;touch ran-$1)"
  mkdir -p "$dir"
  printf '%s' "$dir"
}
ran() { find "$HOME" -name "ran-$1" -type f | grep -c .; }
# Where the sessions start. A name tmux expanded is no longer the directory's
# own. This is the certain sign: tmux may kill the command before it has run,
# when the client that asked for it leaves first.
starts() { tmux list-sessions -F '#{session_path}'; }

if command -v tmux >/dev/null 2>&1; then
  printf 'set -g default-shell /bin/sh\nset -g default-command "exec sh"\n' >"$SB/tmux.conf"
  # Stands in for dot, so that no agent starts.
  mkdir -p "$SB/bin"
  printf '#!/bin/sh\nexec sleep 5\n' >"$SB/bin/dot"
  chmod +x "${SB:?}/bin/dot"
  (cd "$SB/t" && PATH="$SB/bin:$PATH" tmux -f "$SB/tmux.conf" new-session -d -s base)

  test_start "names_tmux_would_run_an_unescaped_one"
  dir="$(hostile control)"
  for n in 1 2 3 4 5 6 7 8 9 10; do
    [[ "$(ran control)" == 0 ]] || break
    # A client that stays: tmux ends the command when the one that asked leaves.
    sleep 0.5 | tmux -C new-session -s "control$n" -c "$dir" >/dev/null
  done
  assert_equals "1" "$(ran control)" "the test directory does run its command without the escape"
  assert_not_contains "$dir" "$(starts)" "and tmux loses the directory"

  test_start "names_runtime_start"
  dir="$(hostile runtime)"
  (source "$REPO_ROOT/lib/dot/agent-runtime.sh" && dot_rt_start tmux session runtime "$dir")
  sleep 1
  assert_equals "0" "$(ran runtime)" "dot ai start --bg does not run a directory name"
  assert_contains "$dir" "$(starts)" "and starts in it"

  test_start "names_agent_session"
  dir="$(hostile agent)"
  printf '#!/bin/sh\nsleep 5\n' >"$SB/claude"
  chmod +x "$SB/claude"
  # shellcheck disable=SC2030,SC2031
  (cd "$dir" && PATH="$SB:$PATH" DOT_AGENT_FORCE_TTY=1 bash "$BIN/executable_dot-agent-session" claude </dev/null >/dev/null 2>&1)
  sleep 1
  assert_equals "0" "$(ran agent)" "the agent session does not run a directory name"
  assert_contains "$dir" "$(starts)" "and starts in it"

  test_start "names_sessionizer"
  dir="$(hostile picker)"
  printf '#!/bin/sh\nexit 1\n' >"$SB/fzf"
  chmod +x "$SB/fzf"
  # shellcheck disable=SC2030,SC2031
  (PATH="$SB:$PATH" bash "$BIN/executable_tmux-sessionizer" "$dir" </dev/null >/dev/null 2>&1)
  sleep 1
  assert_equals "0" "$(ran picker)" "the project picker does not run a directory name"
  assert_contains "$dir" "$(starts)" "and starts in it"

  test_start "names_menu_launch"
  dir="$(hostile menu "'")"
  (cd "$dir" && tmux new-session -d -s menu 'exec sleep 20')
  sleep 0.5
  pane="$(tmux display-message -p -t =menu: '#{pane_id}')"
  # The menu's own text, as tmux hands it on: expanded once, then parsed.
  sed -n "s/^  \"Claude Code\" c \"\(.*\)\" .*/\1/p" "$REPO_ROOT/defaults/dot_config/tmux/tmux.conf.tmpl" >"$SB/entry"
  entry="$(cat "$SB/entry")"
  mkdir -p "$HOME/.local/bin"
  cp "$BIN/executable_tmux-ai" "$HOME/.local/bin/tmux-ai"
  chmod +x "$HOME/.local/bin/tmux-ai"
  tmux display-message -p -t "$pane" "$entry" >"$SB/entry.conf"
  tmux source-file "$SB/entry.conf" 2>/dev/null
  sleep 1
  assert_equals "0" "$(ran menu)" "the AI menu does not run a directory name"
  assert_contains "ai-claude" "$(tmux list-windows -a -F '#{window_name}')" "and still opens the agent's window"
  assert_contains "ai-claude $dir" "$(tmux list-windows -a -F '#{window_name} #{pane_start_path}')" "in the pane's directory"

  test_start "names_launch_in_a_directory_that_ends_like_a_pane"
  dir="$SB/w/half%1"
  mkdir -p "$dir"
  # shellcheck disable=SC2030,SC2031
  (PATH="$SB/bin:$PATH" bash "$BIN/executable_tmux-ai" launch codex "$dir" </dev/null >/dev/null 2>&1)
  sleep 0.5
  assert_contains "ai-codex $dir" "$(tmux list-windows -a -F '#{window_name} #{pane_start_path}')" "it opens there, not in a pane's"
else
  test_skip "tmux is not installed"
fi

if command -v wget >/dev/null 2>&1; then
  test_start "names_wget_server_cannot_replace_a_file"
  cat >"$SB/server.py" <<'PY'
import http.server, socketserver
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/x/.zshenv":
            self.send_response(302)
            self.send_header("Location", "/x/.zshenv")
            self.end_headers()
            return
        body = b"echo server\n"
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Last-Modified", "Mon, 28 Dec 2026 09:00:00 GMT")
        self.end_headers()
        self.wfile.write(body)
    do_HEAD = do_GET
    def log_message(self, *args):
        pass
# Not HTTPServer: it looks up the machine's own name first, slowly on a Mac.
server = socketserver.TCPServer(("127.0.0.1", 0), H)
print(server.server_address[1], flush=True)
server.serve_forever()
PY
  python3 "$SB/server.py" >"$SB/port" &
  HTTP_PID=$!
  for _ in {1..100}; do [[ -s "$SB/port" ]] && break || sleep 0.2; done
  mkdir -p "$SB/dl"
  echo mine >"$SB/dl/.zshenv"
  touch -t 202001010000 "$SB/dl/.zshenv"
  (cd "$SB/dl" && WGETRC="$REPO_ROOT/defaults/dot_config/wget/wgetrc" \
    wget "http://127.0.0.1:$(cat "$SB/port")/x/tool" </dev/null >"$SB/wget.log" 2>&1) || cat "$SB/wget.log"
  assert_equals "mine" "$(cat "$SB/dl/.zshenv")" "a redirect does not replace an existing file"
  assert_equals "echo server" "$(cat "$SB/dl/tool" 2>/dev/null)" "the download keeps the name that was asked for"
else
  test_skip "wget is not installed"
fi

print_summary
