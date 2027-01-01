#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# What is copied in a tmux on another computer reaches the clipboard of the
# terminal you sit at: tmux sends it as OSC 52, which Ghostty, Kitty and
# WezTerm take. ssh, sshd and tmux are real, with the configuration that is
# installed; the bytes that arrive are read before a terminal hides them.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"
source "$SCRIPT_DIR/../framework/ssh_server.sh"

for tool in tmux chezmoi ssh; do
  command -v "$tool" >/dev/null 2>&1 && continue
  echo "SKIP: $tool is not installed"
  echo "RESULTS:0:0:0"
  exit 0
done

WORK="$(cd "$(mktemp -d /tmp/dot-clip.XXXXXX)" && pwd -P)"
unset TMUX TMUX_PANE
TOOLS="$WORK/tools"
# Every tmux here is given its socket by path. With a folder in TMUX_TMPDIR it
# would fall back to the server of the person who runs the test when that
# folder is missing. Nothing ends a server: only sessions of these sockets end.
REAL_TMUX="$(command -v tmux)"
ROUND=0 OUTER=o0
inner() { "$REAL_TMUX" -S "$WORK/i$ROUND" "$@"; }
screen() { "$REAL_TMUX" -S "$WORK/$OUTER" "$@"; }
# end_sessions inner|screen: those of that socket, one by one.
end_sessions() {
  local id
  for id in $("$1" list-sessions -F '#{session_id}' 2>/dev/null); do "$1" kill-session -t "$id" 2>/dev/null; done
}
# next_round: new sockets, so nothing waits for the last ones to be gone. The
# tmux that the shells find uses the inner one.
next_round() {
  end_sessions screen
  end_sessions inner
  ROUND=$((ROUND + 1)) OUTER="o$((ROUND + 1))"
  printf '#!/bin/sh\nexec "%s" -S "%s" "$@"\n' "$REAL_TMUX" "$WORK/i$ROUND" >"${TOOLS:?}/tmux"
  chmod +x "${TOOLS:?}/tmux"
}
clean() {
  end_sessions screen
  end_sessions inner
  stop_sshd
  rm -rf "${WORK:?}"
}
trap clean EXIT
mkdir -p "$TOOLS" "$WORK/home/work"
git -C "$WORK/home/work" init -q
chezmoi execute-template --source "$REPO_ROOT" <"$REPO_ROOT/defaults/dot_config/tmux/tmux.conf.tmpl" >"$WORK/tmux.conf"
start_sshd || {
  echo "SKIP: no sshd can be started here"
  echo "RESULTS:0:0:0"
  exit 0
}

until_true() {
  local i
  for ((i = 0; i < 80; i++)); do
    "$@" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}
# arrives TEXT: it came as OSC 52, for the clipboard. A multiple of three
# letters, or what follows it would change its last ones.
arrives() { LC_ALL=C grep -aqE $'\033\\]52;c?;'"$(printf '%s' "$1" | base64)" "$WORK/bytes"; }
is_attached() { [[ -n "$(inner list-clients 2>/dev/null)" ]]; }

# connect TERM COMMAND: a terminal of that name, whose bytes are kept.
connect() {
  next_round
  : >"$WORK/bytes"
  cat >"$WORK/login" <<LOGIN
cd '$WORK/home/work'
exec env -i HOME='$WORK/home' SHELL=/bin/sh PATH='$TOOLS:$PATH' TERM="\$TERM" SSH_TTY="\$SSH_TTY" SSH_CONNECTION="\$SSH_CONNECTION" \
  LANG=C.UTF-8 DOT_AGENT_CONTINUUM_WAIT=0 $2
LOGIN
  screen -f /dev/null new-session -d -s terminal -x 80 -y 20 "sleep 0.3; TERM=$1 $SSH_COMMAND; sleep 60"
  screen pipe-pane -t "=terminal:" "cat >>'$WORK/bytes'"
  until_true is_attached
}

# connect_plain COMMAND: the same without a tmux there.
connect_plain() {
  is_attached() { shows_text; }
  shows_text() { screen capture-pane -p -t "=terminal:" | grep -q yanked; }
  connect xterm-256color "$1"
}

for term in xterm-256color xterm-kitty xterm-ghostty tmux-256color; do
  infocmp "$term" >/dev/null 2>&1 || continue
  test_start "copied_over_ssh_from_$term"
  connect "$term" "tmux -f '$WORK/tmux.conf' new-session -s CLA-work 'printf \"copy-this-words\\n\"; cat'"
  until_true inner has-session -t "=CLA-work:"
  sleep 0.5
  for key in Enter y MouseDragEnd1Pane; do
    : >"$WORK/bytes"
    inner copy-mode -t "=CLA-work:"
    inner send-keys -t "=CLA-work:" -X history-top
    inner send-keys -t "=CLA-work:" -X select-line
    # The key as it is bound, whatever it does besides.
    action="$(inner list-keys -T copy-mode-vi "$key" | sed 's/^.*send-keys -X //')"
    eval "inner send-keys -t '=CLA-work:' -X $action"
    assert_true "until_true arrives copy-this-words" "$key: reaches the terminal"
  done
  : >"$WORK/bytes"
  inner respawn-pane -k -t "=CLA-work:" "printf '\\033]52;c;$(printf 'from-the-agent!' | base64)\\007'; cat"
  assert_true "until_true arrives from-the-agent!" "what an AI tool copies does, too"
done

test_start "a_terminal_that_the_other_computer_does_not_know"
printf '#!/bin/sh\nexec sleep 60\n' >"$WORK/claude"
chmod +x "${WORK:?}/claude"
PATH="$WORK:$PATH" connect xterm-not-known-there "bash '$REPO_ROOT/defaults/dot_local/bin/executable_dot-agent-session' claude"
assert_equals "CLA-work" "$(inner list-clients -F '#{client_session}' 2>/dev/null)" "the session opens all the same"

if command -v nvim >/dev/null 2>&1; then
  test_start "neovim_over_ssh_without_tmux"
  printf 'yanked-from-vim\n' >"$WORK/home/work/text"
  sed '/^local opt = /,$!d' "$REPO_ROOT/defaults/dot_config/nvim/lua/config/options.lua" >"$WORK/options.lua"
  connect_plain "nvim -u '$WORK/options.lua' -i NONE text"
  sleep 1
  screen send-keys -t "=terminal:" "0y\$"
  assert_true "until_true arrives yanked-from-vim" "a yank reaches the terminal"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
