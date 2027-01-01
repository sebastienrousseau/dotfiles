#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# An AI tool typed at the prompt of each shell runs in a session named after
# it and the repository (docs/SESSIONS.md): in a plain terminal, inside your
# own session, and over SSH. The shells, tmux, ssh and sshd are real; the
# terminal is a pane of another tmux server, and the AI tools are stand-ins.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"
source "$SCRIPT_DIR/../framework/ssh_server.sh"

if ! command -v tmux >/dev/null 2>&1; then
  echo "SKIP: tmux is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Under /tmp: tmux's socket path must fit sun_path.
WORK="$(cd "$(mktemp -d /tmp/dot-shells.XXXXXX)" && pwd -P)"
CONFIG="$REPO_ROOT/defaults/dot_config"
TOOLS="$WORK/tools" HOUSE="$WORK/home" REPO="$WORK/src/beonux-terminal"
unset TMUX TMUX_PANE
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
  # fish makes its completions in the background, and may still be writing.
  local try
  for try in 1 2 3 4 5; do
    rm -rf "${WORK:?}" 2>/dev/null && return 0
    sleep "0.$((try * 2))"
  done
  rm -rf "${WORK:?}"
}
trap clean EXIT

mkdir -p "$TOOLS" "$HOUSE/.config/bash" "$REPO"
git -C "$REPO" init -q
cp "$REPO_ROOT/defaults/dot_local/bin/executable_dot-agent-session" "${TOOLS:?}/dot-agent-session"
for tool in claude codex opencode; do
  # It says who it is, and stays like a screen does.
  printf '#!/bin/sh\necho "$(basename "$0") $*" >>"%s/started"\nexec sleep 60\n' "$WORK" >"${TOOLS:?}/$tool"
done
chmod +x "${TOOLS:?}"/*
SAFE_PATH="$TOOLS:$PATH"

# What each shell is started with: the file that chezmoi gives it, and no other.
cat "$CONFIG/bash/46-agent-session.bash" >"$WORK/rc.bash"
mkdir -p "$WORK/zdot"
cat "$CONFIG/zsh/rc.d/46-agent-session.zsh" >"$WORK/zdot/.zshrc"
# It keeps Ubuntu's /etc/zsh/zshrc out of the session's shell: that one may ask a
# question, and would take the first letter of the agent's command for the answer.
cat "$CONFIG/zsh/dot_zshenv" >"$WORK/zdot/.zshenv"
cat "$CONFIG/fish/conf.d/46-agent-session.fish" >"$WORK/rc.fish"
render() { chezmoi execute-template --source "$REPO_ROOT" <"$1"; }
has_nu() { command -v nu >/dev/null && command -v chezmoi >/dev/null && render "$CONFIG/nushell/functions.nu.tmpl" >"$WORK/rc.nu" 2>/dev/null; }
has_pwsh() {
  command -v pwsh >/dev/null &&
    sed -n '/^# Agent session wrapper/,$p' "$CONFIG/powershell/Microsoft.PowerShell_profile.ps1.tmpl" >"$WORK/rc.ps1"
}
SHELLS=()
for sh in bash zsh fish; do command -v "$sh" >/dev/null 2>&1 && SHELLS+=("$sh"); done
has_nu && SHELLS+=(nu)
has_pwsh && SHELLS+=(pwsh)
shell_command() {
  case "$1" in
    bash) echo "bash --noprofile --rcfile $WORK/rc.bash -i" ;;
    zsh) echo "env ZDOTDIR=$WORK/zdot zsh -d -i" ;;
    fish) echo "fish --no-config -i -C 'source $WORK/rc.fish'" ;;
    nu) echo "nu --no-std-lib --env-config /dev/null --config $WORK/rc.nu" ;;
    pwsh) echo "pwsh -NoLogo -NoProfile -NoExit -File $WORK/rc.ps1" ;;
  esac
}

# until_true COMMAND...: up to half a minute: a busy computer starts a
# shell slowly, and one that is not busy waits no longer than it must.
until_true() {
  local i
  for ((i = 0; i < 300; i++)); do
    "$@" 2>/dev/null && return 0
    sleep 0.1
  done
  return 1
}
names() { inner list-sessions -F '#{session_name}' 2>/dev/null | sort | paste -sd ' ' -; }
shows() { screen capture-pane -p -t "=terminal:" | grep -qF -e "$1"; }
# is_left SHELL: the pane is back at its shell.
is_left() { [[ "$(inner list-panes -t "=CLA-beon-termi:" -F '#{pane_current_command}')" == "$1" ]] && sleep 1; }
is_shown() { [[ "$(inner list-clients -F '#{client_session}')" == "$1" ]]; }
has_no_client() { [[ -z "$(inner list-clients)" ]]; }
names_are() { [[ "$(names)" == "$1" ]]; }
has_started() { grep -qF -e "$1" "$WORK/started"; }

# terminal COMMAND: a new terminal that runs it, in the repository.
terminal() {
  next_round
  : >"$WORK/started"
  screen -f /dev/null new-session -d -s terminal -x 60 -y 15 -c "$REPO" \
    "env -u TMUX -u TMUX_PANE HOME='$HOUSE' SHELL='$LOGIN_SHELL' PATH='$SAFE_PATH' DOT_AGENT_CONTINUUM_WAIT=0 $1; sleep 60"
}
# type_line TEXT: once the shell answers. The answer differs from what is typed.
type_line() { screen send-keys -t "=terminal:" "$1" Enter; }
is_ready() {
  # Said in two parts, so that the line typed is not taken for the answer.
  case "${SHELLS[0]}" in
    nu) type_line 'print ("ready-" + "steady")' ;;
    pwsh) type_line '"ready-" + "steady"' ;;
    *) type_line 'echo ready-""steady' ;;
  esac
  sleep 0.3
  shows "ready-steady"
}

# try_shell WHERE COMMAND: the whole round in one shell.
try_shell() {
  terminal "$2"
  until_true is_ready || {
    assert_equals "a prompt" "$(screen capture-pane -p -t "=terminal:" | tail -5)" "$1: the shell starts"
    return
  }
  type_line "claude --resume"
  until_true has_started "claude --name"
  assert_equals "claude --name CLA-beon-termi --remote-control CLA-beon-termi --resume" "$(cat "$WORK/started")" \
    "$1: Claude Code starts once, with the name and its options"
  assert_equals "CLA-beon-termi" "$(names)" "$1: in a session of that name"
  assert_equals "claude $REPO" \
    "$(inner show-options -qv -t "=CLA-beon-termi:" @dot_agent_bin) $(inner show-options -qv -t "=CLA-beon-termi:" @dot_repo)" \
    "$1: which says its tool and repository"
  assert_true "until_true shows CLA-beon" "$1: and the terminal shows it"
}

# Each shell in a run of its own, all at once: this file again, with its name.
if [[ $# -eq 0 ]]; then
  for sh in "${SHELLS[@]}"; do
    bash "${BASH_SOURCE[0]}" "$sh" >"$WORK/$sh.out" 2>&1 &
  done
  wait
  for sh in "${SHELLS[@]}"; do
    grep -v '^RESULTS:' "$WORK/$sh.out"
    IFS=: read -r _ run passed failed < <(grep '^RESULTS:' "$WORK/$sh.out" || echo "RESULTS:1:0:1")
    TESTS_RUN=$((TESTS_RUN + run)) TESTS_PASSED=$((TESTS_PASSED + passed)) TESTS_FAILED=$((TESTS_FAILED + failed))
  done
  echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
  exit "$((TESTS_FAILED > 0 ? 1 : 0))"
fi
SHELLS=("$1")
# The shell that tmux opens the session with: the login shell.
LOGIN_SHELL="$(command -v "$1")"
: >"$HOUSE/.zshrc" # without one, zsh asks a new user its questions

for sh in "${SHELLS[@]}"; do
  test_start "a_plain_terminal_with_$sh"
  try_shell "$sh" "$(shell_command "$sh")"
  # The agent ends and leaves its session with a shell; the next one uses it.
  inner detach-client -s "=CLA-beon-termi"
  inner send-keys -t "=CLA-beon-termi:" C-c
  until_true is_left "$sh"
  : >"$WORK/started"
  type_line "claude again"
  until_true has_started again
  assert_equals "CLA-beon-termi 1" "$(names) $(wc -l <"$WORK/started" | tr -d ' ')" "$sh: a session left with a shell gets the agent"
  # Back at the prompt, another tool gets its own session, and one that is only
  # asked for something opens none.
  inner detach-client -s "=CLA-beon-termi"
  type_line "opencode models"
  until_true has_started "opencode models"
  assert_equals "CLA-beon-termi" "$(names)" "$sh: 'opencode models' opens no session"
done

test_start "inside_your_own_session"
for sh in "${SHELLS[@]}"; do
  terminal "tmux -f /dev/null new-session -s MASTER-beon-termi \"$(shell_command "$sh")\""
  until_true is_ready
  type_line "codex"
  until_true names_are "MASTER-beon-termi OAI-beon-termi"
  assert_equals "MASTER-beon-termi OAI-beon-termi" "$(names)" "$sh: the agent gets its own beside yours"
  until_true has_started codex
  until_true is_shown OAI-beon-termi
  assert_equals "OAI-beon-termi" "$(inner list-clients -F '#{client_session}')" "$sh: and the terminal is switched to it"
done

test_start "over_ssh"
if command -v ssh >/dev/null 2>&1 && start_sshd; then
  for sh in "${SHELLS[@]}"; do
    # What a login gives: the terminal's name, and nothing else of this shell.
    cat >"$WORK/login" <<LOGIN
cd '$REPO'
exec env -i HOME='$HOUSE' SHELL='$LOGIN_SHELL' PATH='$SAFE_PATH' TERM="\$TERM" SSH_TTY="\$SSH_TTY" SSH_CONNECTION="\$SSH_CONNECTION" \
  LANG=C.UTF-8 DOT_AGENT_CONTINUUM_WAIT=0 $(shell_command "$sh")
LOGIN
    try_shell "$sh over SSH" "$SSH_COMMAND"
    # The line drops. The agent works on, and the next login finds it.
    end_sessions screen
    until_true has_no_client
    assert_equals "CLA-beon-termi" "$(names)" "$sh over SSH: the agent outlives the connection"
    OUTER=again
    screen -f /dev/null new-session -d -s terminal -x 60 -y 15 "$SSH_COMMAND"
    until_true is_ready
    type_line "claude"
    until_true shows "CLA-beon"
    assert_equals "CLA-beon-termi 1 1" "$(names) $(inner list-clients | wc -l | tr -d ' ') $(grep -c claude "$WORK/started")" \
      "$sh over SSH: which joins it and starts no second one"
  done
else
  echo "  SKIP: no sshd can be started here"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
