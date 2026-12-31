#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# One real use of each area that no other job uses for real: the commands of
# this checkout against the programs they drive (tmux, the system's sandbox,
# mise, sshd, ssh-keygen, fzf, direnv, the firewall), looking at what those programs
# then say. docs/operations/REAL_SYSTEM_TESTS.md is the list of all areas.
#
#   tools/ci/drill-areas.sh             # every step (changes $HOME and the system)
#   tools/ci/drill-areas.sh STEP...     # only these, with the dot on PATH
#   tools/ci/drill-areas.sh --list      # the steps, in order
#
# It installs this checkout with `install.sh --minimal`, uses no account and no
# secret, and goes on after a step that failed, so one run shows every fault.
#
# It runs only on a disposable machine, a CI runner or one where you set
# DRILL_DISPOSABLE=1. It needs git, curl, jq, go, tmux, fzf, direnv, fish, zsh,
# minisign, sshd, and on Linux bubblewrap and ufw. Bash 3.2 compatible: a Mac
# starts it with that.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# The firewall comes last: nothing after it could be stopped by it. ai brings
# mise to a machine without it, and tool needs it.
STEPS="install shell session agent ui top mcp attest cli ai tool fleet_posture fleet_apply cert lock firewall"
STEP_SECONDS="${DRILL_STEP_SECONDS:-300}"
SSHD_PID=""

fail() {
  printf 'drill: %s\n' "$*" >&2
  return 1
}

# same EXPECTED ACTUAL WHAT: stop the step unless they are equal.
same() { [[ "$1" == "$2" ]] || fail "$3: expected \"$1\", got \"$2\""; }

# has PART TEXT WHAT: stop the step unless PART is in TEXT.
has() { [[ "$2" == *"$1"* ]] || fail "$3: expected \"$1\" in: $2"; }

# until_true SECONDS COMMAND...: wait for something another program does.
until_true() {
  local left=$(($1 * 5))
  shift
  until "$@"; do
    ((left-- > 0)) || return 1
    sleep 0.2
  done
}

# --- The steps ----------------------------------------------------------------

step_install() {
  [[ ! -e "$HOME/.dotfiles" ]] || fail "$HOME/.dotfiles exists already: this is not a fresh machine"
  git clone -q "$ROOT" "$HOME/.dotfiles"
  bash "$HOME/.dotfiles/install.sh" --force --minimal
  same "$("$ROOT/bin/dot" --version)" "$(dot --version)" "dot --version"
}

# The startup caches: what direnv writes today, and a shell that takes it.
step_shell() {
  local cache="${XDG_CACHE_HOME:-$HOME/.cache}" sh
  dot shell update
  same "bash fish zsh" "$(dot shell status --json | jq -r '[.caches[].shell | select(. != "nushell")] | sort | join(" ")')" \
    "the shells with a cache"
  for sh in bash zsh; do
    # shellcheck disable=SC2016 # that shell expands it
    has _direnv_hook "$("$sh" -c '. "$1" && typeset -f' "$sh" "$cache/$sh/direnv-init.$sh")" "direnv's hook in $sh"
  done
  fish -c 'source $argv[1]; and functions -q __direnv_export_eval' "$cache/fish/direnv-init.fish" ||
    fail "fish does not take direnv's hook"
  dot shell clean
  same 0 "$(dot shell status --json | jq '.caches | length')" "the caches after dot shell clean"
}

# On a tmux server of our own: its socket is in $WORK.
step_session() {
  export TMUX_TMPDIR="$WORK"
  unset TMUX
  dot session new drill sleep 600
  # tmux names itself until the shell it started has become the command.
  until_true 10 tmux_runs sleep || same sleep "$(tmux_command)" "what tmux runs"
  has drill "$(dot session list)" "dot session list"
  tmux kill-session -t =drill
  dot session restore --yes
  tmux has-session -t =drill || fail "the session is not back after dot session restore"
  dot session stop drill
  ! tmux has-session -t =drill 2>/dev/null || fail "the session is still there after dot session stop"
}

tmux_command() { tmux list-panes -t =drill -F '#{pane_current_command}'; }
tmux_runs() { [[ "$(tmux_command)" == "$1" ]]; }

# The system's own sandbox: what is written here arrives, elsewhere it cannot.
step_agent() {
  mkdir -p "$WORK/project"
  # `|| return`: with -e, bash 3.2 goes on after a ( ) that failed.
  (
    cd "$WORK/project" || exit
    # shellcheck disable=SC2016 # the sandboxed shell expands it
    ! dot agent run sh -c 'echo in >inside; echo out >"$HOME/drill-outside"' ||
      fail "writing outside the project was not refused"
  ) || return 1
  same in "$(cat "$WORK/project/inside")" "the file written in the project"
  [[ ! -e "$HOME/drill-outside" ]] || fail "the sandbox let a file into the home"
}

# A real fzf on a real terminal: the second line, picked with the keyboard.
step_ui() {
  export TMUX_TMPDIR="$WORK"
  unset TMUX
  printf 'first\nsecond\n' >"$WORK/lines"
  tmux new-session -d -s ui -x 100 -y 30 "dot ui select <'$WORK/lines' >'$WORK/picked'"
  until_true 20 screen_has second || fail "the picker did not come up"
  tmux send-keys -t =ui: second
  until_true 10 screen_has "> second" || fail "the picker did not take the typed word"
  tmux send-keys -t =ui: Enter
  until_true 10 test -s "$WORK/picked" || fail "nothing was picked"
  same second "$(cat "$WORK/picked")" "the picked line"
}

screen_has() { [[ "$(tmux capture-pane -p -t =ui: 2>/dev/null)" == *"$1"* ]]; }

step_top() {
  has "$(uname -m)" "$(dot top)" "the platform dot top shows"
}

# An MCP client's first three messages, to the server dot starts.
step_mcp() {
  local said
  said="$({
    echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"drill","version":"1"}}}'
    echo '{"jsonrpc":"2.0","method":"notifications/initialized"}'
    echo '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
    echo '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"fleet-status","arguments":{}}}'
  } | dot mcp serve)"
  same dotfiles-mcp "$(jq -r 'select(.id == 1).result.serverInfo.name' <<<"$said")" "the server's name"
  same true "$(jq 'select(.id == 2).result.tools | length > 0' <<<"$said")" "the server has tools"
  same false "$(jq 'select(.id == 3) | has("error") or (.result.isError // false)' <<<"$said")" "a tool that failed"
  dot mcp check
}

step_attest() {
  dot attest export "$WORK/evidence.json"
  same "$(dot --version)" "dot $(jq -r .dotfiles_version "$WORK/evidence.json")" "the version in the evidence"
}

# The public registry: its signature, one module, and that module gone again.
step_cli() {
  local preset="$HOME/.config/dotfiles/ai-policy.d/strict.toml"
  dot cli install ai-policy-pack --yes
  [[ -s "$preset" ]] || fail "the module did not install $preset"
  dot cli verify
  dot cli remove ai-policy-pack --yes
  [[ ! -e "$preset" ]] || fail "dot cli remove left $preset"
}

# A version nobody has, through dot, and mise's own answer about it.
step_tool() {
  mkdir -p "$WORK/tools"
  (
    cd "$WORK/tools"
    dot tool set jq@1.7.1
    same 1.7.1 "$(mise current jq)" "the version mise uses"
    same jq-1.7.1 "$(mise exec -- jq --version)" "the program mise installed"
    same 1.7.1 "$(dot tool list --json | jq -r '.tools[] | select(.name == "jq" and .active).version')" "dot tool list"
  )
}

# One agent, at its pin, started for its version: signing in needs an account.
step_ai() {
  local pin
  pin="$(sed -n 's/^"opencode" = "\(.*\)"$/\1/p' "$ROOT/defaults/.chezmoidata.toml")"
  dot ai install opencode --yes
  same "$pin" "$(mise exec -- opencode --version)" "the version of opencode"
  # Tools that are not installed are in the list too, without a version.
  has "$pin" "$(dot ai list | grep OpenCode)" "OpenCode in dot ai list"
}

# drill_key: an SSH key for this run only, in $WORK/key.
drill_key() { [[ -f "$WORK/key" ]] || ssh-keygen -q -t ed25519 -N '' -C drill -f "$WORK/key"; }

# Signed with git's signing key; trusted from its owner, refused when changed.
step_fleet_posture() {
  local rc=0
  drill_key
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=gpg.format GIT_CONFIG_VALUE_0=ssh \
    GIT_CONFIG_KEY_1=user.signingkey GIT_CONFIG_VALUE_1="$WORK/key.pub"
  dot fleet posture export --output "$WORK/posture.json"
  printf 'drill %s\n' "$(cat "$WORK/key.pub")" >"$WORK/signers"
  same "drill" "$(dot fleet posture verify "$WORK/posture.json" --signers "$WORK/signers" --json | jq -r .signer)" "who signed the report"
  jq '.report |= sub("\"node_id\":\""; "\"node_id\":\"another-")' "$WORK/posture.json" >"$WORK/changed.json"
  ! cmp -s "$WORK/posture.json" "$WORK/changed.json" || fail "the changed report is the same"
  # 1 is a report that is trusted, of a machine that fails a check.
  dot fleet posture verify "$WORK/changed.json" --signers "$WORK/signers" || rc=$?
  same 2 "$rc" "the status for a changed report"
}

# start_sshd: an SSH server on this machine only, that lets in only our key.
start_sshd() {
  local port=22022
  drill_key
  cp "$WORK/key.pub" "$WORK/authorized"
  chmod 600 "$WORK/authorized"
  printf '%s\n' "Port $port" "ListenAddress 127.0.0.1" "HostKey $WORK/key" "PidFile none" "UsePAM no" \
    "AuthorizedKeysFile $WORK/authorized" "StrictModes no" "PasswordAuthentication no" >"$WORK/sshd_config"
  "$(PATH="$PATH:/usr/sbin" command -v sshd)" -D -e -f "$WORK/sshd_config" 2>"$WORK/sshd.log" &
  SSHD_PID=$!
  mkdir -p "$HOME/.ssh"
  chmod 700 "$HOME/.ssh"
  printf '%s\n' "Host drill-host" "  HostName 127.0.0.1" "  Port $port" "  IdentityFile $WORK/key" \
    "  UserKnownHostsFile $WORK/known_hosts" >>"$HOME/.ssh/config"
  until_true 10 grep -q "listening on" "$WORK/sshd.log" || fail "sshd did not start: $(cat "$WORK/sshd.log")"
}

# Over a real SSH connection: dot is found there, and a failure is reported.
step_fleet_apply() {
  start_sshd
  printf '[hosts.drill]\nssh = "drill-host"\n' >"$WORK/fleet.toml"
  export DOTFILES_FLEET_HOSTS="$WORK/fleet.toml"
  dot fleet apply --cmd "dot --version >'$WORK/there'"
  same "$(dot --version)" "$(cat "$WORK/there")" "the dot of the other host"
  ! dot fleet apply --cmd "exit 3" || fail "a host that failed was not reported"
}

# A certificate from a CA key of this run, as ssh-keygen reads it.
step_cert() {
  mkdir -p "$HOME/.ssh"
  [[ -f "$HOME/.ssh/id_ed25519" ]] || ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/id_ed25519"
  ssh-keygen -q -t ed25519 -N '' -f "$HOME/.ssh/ca_key"
  dot secret cert new --ttl 1h --principal drill
  has "drill" "$(ssh-keygen -L -f "$HOME/.ssh/id_ed25519-cert.pub" | sed -n '/Principals:/,/Critical/p')" "the certificate's principal"
}

step_lock() {
  [[ "$(uname -s)" == Darwin ]] || return 0 # GNOME's settings need a desktop
  # It ends with 1 where macOS itself waits before it asks for the password:
  # only the owner can change that, by hand.
  DOTFILES_LOCK=1 dot security lock apply || echo "drill: the rest of the lock is set by hand"
  same 300 "$(defaults -currentHost read com.apple.screensaver idleTime)" "the seconds before the screen saver"
}

step_firewall() {
  local tool=/usr/libexec/ApplicationFirewall/socketfilterfw said
  ! dot security firewall apply || fail "the firewall was changed without DOTFILES_FIREWALL=1"
  DOTFILES_FIREWALL=1 dot security firewall apply
  if [[ "$(uname -s)" == Darwin ]]; then
    has enabled "$("$tool" --getglobalstate)" "the macOS firewall"
    has "on" "$("$tool" --getstealthmode)" "its stealth mode"
    dot security firewall show
    return
  fi
  said="$(sudo ufw status verbose)"
  has "Status: active" "$said" "ufw"
  has "deny (incoming)" "$said" "what ufw does with what comes in"
}

# --- The run --------------------------------------------------------------------

# run_step STEP: in a shell of its own, so that errexit holds in it and what it
# sets ends with it.
run_step() {
  trap '[[ -z "$SSHD_PID" ]] || kill "$SSHD_PID"' EXIT
  "step_$1" </dev/null
}

gone() { ! kill -0 "$1" 2>/dev/null; }

# bounded_step STEP: run it, and stop it after STEP_SECONDS. What runs then is
# shown first: a step that hangs says nothing else about why.
bounded_step() {
  local pid
  set -m # a process group of its own
  WORK="$WORK" bash "$ROOT/tools/ci/drill-areas.sh" --step "$1" </dev/null &
  pid=$!
  set +m
  if ! until_true "$STEP_SECONDS" gone "$pid"; then
    fail "$1 did not end in $STEP_SECONDS seconds; what runs:" || ps -eo pid,ppid,stat,args >&2
    kill -9 -- "-$pid" # with the programs it started
  fi
  wait "$pid" 2>/dev/null
}

# run_steps STEP...: every one, also after one that failed, unless that was the
# installation.
run_steps() {
  local step failed=""
  for step in "$@"; do
    echo "== $step"
    bounded_step "$step" || failed+=" $step"
    [[ "$failed" != " install" ]] || break
  done
  [[ -z "$failed" ]] || fail "these steps failed:$failed" || return 1
  echo "drill: passed in ${SECONDS}s"
}

finished() {
  TMUX_TMPDIR="$WORK" tmux kill-server 2>/dev/null || true
  rm -rf "${WORK:?}"
}

main() {
  local step
  if [[ "${1:-}" == --list ]]; then
    printf '%s\n' "$STEPS" | tr ' ' '\n'
    return
  fi
  if [[ "${GITHUB_ACTIONS:-}" != true && "${DRILL_DISPOSABLE:-}" != 1 ]]; then
    echo "drill: this changes \$HOME and the system. Run it on a disposable machine, with DRILL_DISPOSABLE=1." >&2
    return 2
  fi
  # As somebody's own machine, not as a container.
  export DOTFILES_CONTAINER=0 NO_COLOR=1 PATH="$HOME/.local/bin:$PATH"
  if [[ "${1:-}" == --step ]]; then
    run_step "$2"
    return
  fi
  for step in "$@"; do
    [[ " $STEPS " == *" $step "* ]] || fail "there is no step $step; --list names them" || return 2
  done
  WORK="$(mktemp -d)"
  trap finished EXIT
  # shellcheck disable=SC2086 # one word for each step
  [[ $# -gt 0 ]] || set -- $STEPS
  run_steps "$@"
}

main "$@"
