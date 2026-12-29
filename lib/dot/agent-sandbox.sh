#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The agent sandbox (plan P2.17): run an agent where the operating system,
# not a rule the agent could talk its way round, limits it: bubblewrap on
# Linux, sandbox-exec on macOS. docs/AI.md "Sandbox" says what it does and
# does not protect.
#
# Sourced by the ai and agent plugins (through $DOT_SDK), it gives them the
# --sandbox, --no-sandbox and --no-network options, the setting behind them
# (on, unless dot agent mode set MODE --no-sandbox turned it off) and the
# words to put before a command.
# Run, it is those words:
#
#   agent-sandbox.sh [--agent BIN] [--workspace DIR] [--no-network] -- CMD...
#   agent-sandbox.sh [--agent BIN] [--workspace DIR] [--no-network] --show
#
# It never runs CMD unconfined: no backend, or one that does not start, is
# an error. Bash 3.2 compatible.

_SBX_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ── For the commands that start agents ───────────────────────────────────

DOT_SANDBOX=()    # the words before the command; none without a sandbox
_SBX_ASKED=""     # on or off, from the options
_SBX_NET_ASKED=on # off with --no-network

# dot_sandbox_flag WORD: take WORD when it is a sandbox option, else 1.
dot_sandbox_flag() {
  case "$1" in
    --sandbox) _SBX_ASKED=on ;;
    --no-sandbox) _SBX_ASKED=off ;;
    --no-network) _SBX_NET_ASKED=off ;;
    *) return 1 ;;
  esac
}

# dot_sandbox_setting: on or off: $DOT_AGENT_SANDBOX, else what dot agent
# mode set kept, else on. Any word but off counts as on: a typo must not
# unlock, and nor must a file that cannot be read: 1, having said so.
dot_sandbox_setting() {
  local value="${DOT_AGENT_SANDBOX:-}"
  local file="${AGENT_STATE_FILE:-$HOME/.config/dotfiles/agent-mode.env}"
  if [[ -z "$value" && -f "$file" ]]; then
    [[ -r "$file" ]] || {
      _sbx_err "cannot read $file, which says whether agents run in the sandbox"
      return 1
    }
    value="$(sed -n 's/^DOT_AGENT_SANDBOX=//p' "$file" | tail -n 1)"
  fi
  case "$value" in
    off | 0) printf 'off\n' ;;
    *) printf 'on\n' ;;
  esac
}

# dot_sandbox_prepare BIN [DIR]: set DOT_SANDBOX for running BIN with DIR as
# its workspace (default: here), by the options taken and the setting. Tries
# the sandbox first; 1, having said why, when it does not work and nobody
# turned it off.
dot_sandbox_prepare() {
  local want="$_SBX_ASKED"
  DOT_SANDBOX=()
  [[ -n "$want" || "$_SBX_NET_ASKED" == on ]] || want=on
  [[ -n "$want" ]] || want="$(dot_sandbox_setting)" || return 1
  if [[ "$want" == off ]]; then
    [[ "$_SBX_NET_ASKED" == on ]] || {
      _sbx_err "--no-network needs the sandbox: drop --no-sandbox"
      return 2
    }
    return 0
  fi
  DOT_SANDBOX=(bash "$_SBX_DIR/agent-sandbox.sh" --agent "${1##*/}" --workspace "${2:-$PWD}")
  [[ "$_SBX_NET_ASKED" == on ]] || DOT_SANDBOX+=(--no-network)
  DOT_SANDBOX+=(--)
  "${DOT_SANDBOX[@]}" true || {
    _sbx_hint
    _sbx_err "not started: agents run in a sandbox (--no-sandbox runs without one; dot agent mode set MODE --no-sandbox turns it off)"
    return 1
  }
  ! _sbx_holds_home "$(_sbx_real "${2:-$PWD}")" ||
    _sbx_err "${2:-$PWD} holds your home directory, so nothing in it can be changed: start in a project's directory for that"
}

_sbx_err() { printf 'dot sandbox: %s\n' "$1" >&2; }

# _sbx_hint: Ubuntu 24.04 and later let only programs with an AppArmor profile
# make a user namespace, and on 24.04 somebody has to load the one for bwrap.
_SBX_USERNS=/proc/sys/kernel/apparmor_restrict_unprivileged_userns
_sbx_hint() {
  local on=0
  [[ ! -r "$_SBX_USERNS" ]] || read -r on <"$_SBX_USERNS" || true
  [[ "$on" != 1 ]] || _sbx_err "Ubuntu keeps bwrap from working until its AppArmor profile is loaded: docs/AI.md#ubuntu has the commands"
}

# ── The plan: what CMD may write, and what it may not read ───────────────

# shellcheck source=data/agent-sandbox-stores.sh
source "$_SBX_DIR/data/agent-sandbox-stores.sh"

SBX_AGENT="" SBX_WS="$PWD" SBX_NET=on
SBX_WRITE=() SBX_PROTECT=() SBX_HIDE=() SBX_DROPPED=()

# _sbx_path REL: where the home-relative REL is, by the variables that move
# its directory.
_sbx_path() {
  case "$1" in
    .claude/*) printf '%s\n' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/${1#*/}" ;;
    .codex/*) printf '%s\n' "${CODEX_HOME:-$HOME/.codex}/${1#*/}" ;;
    .config/*) printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/${1#*/}" ;;
    .local/share/*) printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/${1#*/*/}" ;;
    .local/state/*) printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/${1#*/*/}" ;;
    *) printf '%s\n' "$HOME/$1" ;;
  esac
}

# _sbx_follow PATH: the file a chain of symlinks ends at.
_sbx_follow() {
  local path="$1" link
  # -e: a chain that loops, or ends nowhere, is not followed.
  while [[ -L "$path" && -e "$path" ]]; do
    link="$(readlink "$path")"
    [[ "$link" == /* ]] || link="${path%/*}/$link"
    path="$link"
  done
  printf '%s\n' "$path"
}

# _sbx_real PATH: PATH with every symlink followed, as the kernel sees it: a
# rule about a link would miss what it points to. Of a missing path, the
# folders that are there: it can be made while the agent runs.
_sbx_real() {
  local path parent
  path="$(_sbx_follow "${1%/}")"
  # With the slash: / itself is an empty path here.
  if [[ -d "$path/" ]]; then
    (cd -P "$path/" && pwd -P)
  elif [[ -e "$path" ]]; then
    printf '%s/%s\n' "$(cd -P "$(dirname "$path")" && pwd -P)" "${path##*/}"
  else
    parent="$(_sbx_real "$(dirname "$path")")"
    printf '%s/%s\n' "${parent%/}" "${path##*/}"
  fi
}

# _sbx_list TABLE BIN: BIN's paths in that roster table, one per line.
_sbx_list() {
  local rel
  [[ -n "$2" ]] || return 0 # an empty name would give the home directory
  ai_roster_list "$1" "$2" | while IFS= read -r rel; do _sbx_path "$rel"; done
}

# _sbx_holds_home DIR: whether DIR is the home directory, or above it.
_sbx_holds_home() { [[ "$(_sbx_real "$HOME")/" == "${1%/}/"* ]]; }

# _sbx_workspace: the directory to start in. The agent may write there, unless
# it holds the home directory, with every store and start-up file.
_sbx_workspace() {
  [[ -d "$SBX_WS" ]] || {
    _sbx_err "no such directory: $SBX_WS"
    return 1
  }
  SBX_WS="$(_sbx_real "$SBX_WS")"
  _sbx_holds_home "$SBX_WS" || SBX_WRITE+=("$SBX_WS")
}

# _sbx_linked FILE: the directory FILE's one line names, seen from FILE's own;
# with a second word, the directory that holds the path named.
_sbx_linked() {
  local line
  IFS= read -r line <"$1" || true
  line="${line#gitdir: }"
  [[ -z "${2:-}" ]] || line="$(dirname "$line")"
  (cd "$(dirname "$1")" && cd -P "$line" && pwd -P) 2>/dev/null
}

# _sbx_worktree_git: when the workspace is a linked git worktree, set SBX_GIT
# to the repository's git directory, which its commits write to. Only when
# that repository names this worktree too: a .git file an earlier agent
# wrote must not open another repository.
_sbx_worktree_git() {
  local dir
  dir="$(_sbx_linked "$SBX_WS/.git")" || return 1
  [[ "${dir%/*}" == */worktrees && -f "$dir/gitdir" ]] || return
  [[ "$(_sbx_linked "$dir/gitdir" parent)" == "$SBX_WS" ]] || return
  SBX_PROTECT+=("$dir/config.worktree")
  SBX_GIT="${dir%/worktrees/*}"
}

# _sbx_make DIR: make a folder the agent is going to need. dot agent policy
# show only tells what would be, so it makes none.
_sbx_make() { [[ "${SBX_SHOWS:-}" == 1 ]] || mkdir -p "$1"; }

# _sbx_git: let the agent commit, but not change what git runs: hooks and
# the configuration stay read-only.
_sbx_git() {
  SBX_GIT="$SBX_WS/.git"
  [[ ! -L "$SBX_GIT" && -e "$SBX_GIT" ]] || return 0
  [[ -d "$SBX_GIT" ]] || _sbx_worktree_git || return 0
  _sbx_make "$SBX_GIT/hooks" 2>/dev/null || true
  # A write path of its own, so that it cannot be moved away and replaced.
  SBX_WRITE+=("$SBX_GIT")
  SBX_PROTECT+=("$SBX_GIT/hooks" "$SBX_GIT/config" "$SBX_GIT/config.worktree")
}

# _sbx_state: the agent's own directories, and the one its hooks report to
# (dot ai wait and dot ai status read it).
_sbx_state() {
  local path hooks
  hooks="$(_sbx_path .local/state/dot/cli/agents)"
  _sbx_make "$hooks"
  SBX_WRITE+=("$(_sbx_real "$hooks")")
  while IFS= read -r path; do
    [[ "$path" != */ ]] || _sbx_make "$path"
    [[ ! -e "$path" && "$path" != */ ]] || SBX_WRITE+=("$(_sbx_real "$path")")
  done < <(_sbx_list STATE "$SBX_AGENT")
  while IFS= read -r path; do
    SBX_PROTECT+=("$(_sbx_real "$path")")
  done < <(_sbx_list PROTECT "$SBX_AGENT")
}

# _sbx_stores: every credential store, one path per line: the list above, the
# installer's copies, where variables put them, and other agents' sign-ins.
_sbx_stores() {
  local name
  printf '%s\n' "$HOME"/.dotfiles.bak.*
  for name in "${_SBX_STORES[@]}"; do _sbx_path "$name"; done
  for name in "${_SBX_STORE_VARS[@]}"; do
    [[ -z "${!name:-}" ]] || printf '%s\n' "${!name}" | tr ':' '\n'
  done
  for name in "${AI_ROSTER_BINS[@]}"; do
    [[ "$name" == "$SBX_AGENT" ]] || _sbx_list SIGN_IN "$name"
  done
}

# _sbx_sockets: the Unix sockets other programs have open under the home
# directory (Linux). A read-only mount does not stop a connection, and an
# ssh-agent or a daemon behind one acts outside the sandbox.
_sbx_sockets() {
  local path home
  home="$(_sbx_real "$HOME")"
  [[ -r /proc/net/unix ]] || return 0
  while read -r _ _ _ _ _ _ _ path; do
    [[ "$path" != "$home"/* || ! -S "$path" ]] || printf '%s\n' "$path"
  done </proc/net/unix | sort -u
}

_sbx_plan() {
  local path
  _sbx_workspace || return 1
  _sbx_holds_home "$SBX_WS" || _sbx_git
  _sbx_state
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    path="${path/#\~\//$HOME/}"
    [[ "$path" == /* ]] || path="$PWD/$path"
    SBX_HIDE+=("$(_sbx_real "$path")")
  done < <(_sbx_stores && _sbx_sockets)
}

# _sbx_secret NAME VALUE: whether a variable is one: by its name, or a URL
# with a password in its value. DIRENV_DIFF and __MISE_DIFF hold the
# environment those tools replaced.
_sbx_secret() {
  case "$1" in
    *_proxy | *_PROXY) return 1 ;;
    *TOKEN | *_TOKEN_* | *SECRET* | *PASSW* | *PASSPHRASE* | *CREDENTIAL*) return 0 ;;
    *_KEY | *APIKEY* | *_PAT | AWS_* | DIRENV_DIFF | __MISE_DIFF) return 0 ;;
  esac
  [[ "$2" =~ ://[^/@[:space:]]+:[^/@[:space:]]+@ ]]
}

# _sbx_env TMP: drop secrets but the agent's own keys, and the addresses of
# the user's agents and desktop; point caches at TMP, since the real ones are
# read-only, and Claude Code too: it does not follow TMPDIR.
_sbx_env() {
  local name keys
  keys=" $(ai_roster_list KEYS "$SBX_AGENT" | tr '\n' ' ')"
  for name in $(compgen -e); do
    if [[ "$keys" != *" $name "* ]] && _sbx_secret "$name" "${!name}"; then
      SBX_DROPPED+=("$name")
      unset "$name"
    fi
  done
  unset SSH_AUTH_SOCK SSH_AGENT_PID GPG_AGENT_INFO DBUS_SESSION_BUS_ADDRESS DISPLAY WAYLAND_DISPLAY XAUTHORITY
  export TMPDIR="$1" CLAUDE_CODE_TMPDIR="$1" XDG_CACHE_HOME="$1/cache" GOCACHE="$1/cache/go-build" npm_config_cache="$1/cache/npm"
}

# ── Linux: bubblewrap ────────────────────────────────────────────────────

# _sbx_bwrap_base: sets SBX_ARGS: everything read-only, with /tmp, /run (the
# D-Bus, ssh-agent, Docker and Wayland sockets) and /dev replaced.
_sbx_bwrap_base() {
  local path
  SBX_ARGS=(--unshare-user --unshare-ipc --unshare-pid --unshare-uts --die-with-parent --cap-drop ALL
    --ro-bind / / --dev /dev --proc /proc --tmpfs /tmp)
  for path in /var/tmp /run; do
    [[ ! -d "$path" || -L "$path" ]] || SBX_ARGS+=(--tmpfs "$path")
  done
  # Name lookups need the file /etc/resolv.conf points to.
  path="$(_sbx_real /etc/resolv.conf)"
  [[ "$path" != /run/* ]] || SBX_ARGS+=(--ro-bind "${path%/*}" "${path%/*}")
  SBX_ARGS+=(--ro-bind-try /run/current-system /run/current-system) # NixOS
  path="$(_sbx_real "$HOME")"
  case "$path" in
    /tmp/* | /var/tmp/* | /run/*) SBX_ARGS+=(--ro-bind "$path" "$path") ;;
  esac
}

# _sbx_bwrap_paths: the plan's paths, in the order that lets the later, more
# protective mount cover the earlier one.
_sbx_bwrap_paths() {
  local path
  for path in "${SBX_WRITE[@]}"; do
    # Only dot agent policy show has one that is not there yet.
    [[ ! -e "$path" ]] || SBX_ARGS+=(--bind "$path" "$path")
  done
  for path in ${SBX_PROTECT[@]+"${SBX_PROTECT[@]}"}; do
    [[ ! -e "$path" ]] || SBX_ARGS+=(--ro-bind "$path" "$path")
  done
  for path in "${SBX_HIDE[@]}"; do
    if [[ -d "$path" ]]; then
      SBX_ARGS+=(--perms 0500 --tmpfs "$path")
    elif [[ -e "$path" ]]; then
      SBX_ARGS+=(--ro-bind /dev/null "$path")
    fi
  done
}

# _sbx_linux CMD...: become CMD in the sandbox.
_sbx_linux() {
  local tiocsti=1
  _sbx_bwrap_base
  _sbx_bwrap_paths
  [[ "$SBX_NET" == on ]] || SBX_ARGS+=(--unshare-net)
  # Where the kernel still lets a program type into its terminal (TIOCSTI),
  # take the terminal away: no job control, and no resize signal.
  [[ ! -r /proc/sys/dev/tty/legacy_tiocsti ]] || read -r tiocsti </proc/sys/dev/tty/legacy_tiocsti
  [[ "$tiocsti" == 0 ]] || SBX_ARGS+=(--new-session)
  _sbx_env /tmp
  export XDG_RUNTIME_DIR=/tmp
  exec bwrap "${SBX_ARGS[@]}" --chdir "$SBX_WS" -- "$@"
}

# ── macOS: sandbox-exec ──────────────────────────────────────────────────

# _sbx_rule HEAD PATH...: one profile rule for PATH and everything below it.
_sbx_rule() {
  local head="$1" path
  shift
  [[ $# -gt 0 ]] || return 0
  printf '(%s' "$head"
  for path in "$@"; do
    path="${path//\\/\\\\}"
    printf '\n  (%s "%s")' "${SBX_FILTER:-subpath}" "${path//\"/\\\"}"
  done
  printf ')\n'
}

# _sbx_parents PATH...: every directory above each PATH.
_sbx_parents() {
  local path
  for path in "$@"; do
    while path="${path%/*}" && [[ -n "$path" ]]; do printf '%s\n' "$path"; done
  done | sort -u
}

# _sbx_profile_net: the network, if it is on, and of the Unix sockets only
# the system's name lookup and log: ssh-agent, Docker and tmux have theirs
# under /private and the home directory.
_sbx_profile_net() {
  [[ "$SBX_NET" == on ]] || return 0
  cat <<'EOF'
(allow network* system-socket)
(deny network-outbound (remote unix-socket (subpath "/")))
(allow network-outbound (literal "/private/var/run/mDNSResponder") (literal "/private/var/run/syslog"))
(allow mach-lookup
  (global-name "com.apple.networkd") (global-name "com.apple.ocspd")
  (global-name "com.apple.trustd") (global-name "com.apple.trustd.agent")
  (global-name "com.apple.TrustEvaluationAgent")
  (global-name "com.apple.SystemConfiguration.DNSConfiguration")
  (global-name "com.apple.SystemConfiguration.configd"))
EOF
}

# _sbx_profile TMP: the whole profile, TMP being the private temp directory.
_sbx_profile() {
  local path
  local -a parents=()
  cat "$_SBX_DIR/data/agent-sandbox.sb"
  _sbx_profile_net
  [[ " ${AI_ROSTER_KEYCHAIN[*]} " != *" $SBX_AGENT "* ]] ||
    printf '(allow mach-lookup (global-name "com.apple.SecurityServer") (global-name "com.apple.securityd.xpc"))\n'
  _sbx_rule "allow file-write*" "$1" "${SBX_WRITE[@]}"
  _sbx_rule "deny file-write*" ${SBX_PROTECT[@]+"${SBX_PROTECT[@]}"}
  _sbx_rule "deny file-read* file-write*" "${SBX_HIDE[@]}"
  # A directory moved away would take its paths out of these rules.
  while IFS= read -r path; do parents+=("$path"); done < <(
    _sbx_parents "${SBX_WRITE[@]/%//.}" ${SBX_PROTECT[@]+"${SBX_PROTECT[@]}"} "${SBX_HIDE[@]}"
  )
  SBX_FILTER=literal _sbx_rule "deny file-write-unlink" "${parents[@]}"
}

# _sbx_darwin CMD...: run CMD in the sandbox, then remove its temp directory.
_sbx_darwin() {
  local rc=0
  SBX_TMP="$(mktemp -d "${TMPDIR:-/tmp}/dot-sandbox.XXXXXX")" || return 1
  trap 'rm -rf "${SBX_TMP:?}"' EXIT
  SBX_TMP="$(_sbx_real "$SBX_TMP")"
  _sbx_env "$SBX_TMP"
  # For programs that would ask the keychain which certificates to trust.
  [[ -n "${SSL_CERT_FILE:-}" || ! -r /etc/ssl/cert.pem ]] || export SSL_CERT_FILE=/etc/ssl/cert.pem
  # Codex runs its commands through sandbox-exec too, and the two do not nest.
  [[ "${1##*/}" != codex ]] || set -- "$1" -c 'sandbox_mode="danger-full-access"' "${@:2}"
  cd "$SBX_WS" && sandbox-exec -p "$(_sbx_profile "$SBX_TMP")" "$@" || rc=$?
  return "$rc"
}

# ── The program ──────────────────────────────────────────────────────────

# _sbx_backend: the command that makes the sandbox here, or why there is none.
_sbx_backend() {
  local tool package=""
  case "$(uname -s)" in
    Linux) tool=bwrap package=" (package bubblewrap)" ;;
    Darwin) tool=sandbox-exec ;;
    *)
      _sbx_err "there is no sandbox for $(uname -s)"
      return 1
      ;;
  esac
  command -v "$tool" >/dev/null 2>&1 || {
    _sbx_err "$tool is not installed$package"
    return 1
  }
  printf '%s\n' "$tool"
}

# _sbx_run CMD...: CMD in the sandbox, or an error.
_sbx_run() {
  local backend
  backend="$(_sbx_backend)" || return 1
  _sbx_plan || return 1
  if [[ "$backend" == bwrap ]]; then _sbx_linux "$@"; else _sbx_darwin "$@"; fi
}

# _sbx_rows LABEL ITEM...: the items that exist, one per line, LABEL before
# the first. Of "writes" also those the start of the agent would make.
_sbx_rows() {
  local label="$1" all="" item
  [[ "$label" != writes ]] || all=1
  shift
  for item in "$@"; do
    [[ -n "$all" || -e "$item" ]] || continue
    printf '%-11s %s\n' "$label" "$item"
    label=""
  done
}

# _sbx_show: what the sandbox would allow, for dot agent policy show; 1 when
# it does not work here. "works here" only once it has run something.
_sbx_show() {
  local state="does not start here" rc=1 net="cut" SBX_SHOWS=1
  if (_sbx_run true); then state="works here" rc=0; fi
  _sbx_plan || return 1
  _sbx_env /tmp
  [[ "$SBX_NET" != on ]] || net="open, this machine's own services included (--no-network cuts it)"
  printf '%-11s %s\n' backend "$(_sbx_backend 2>/dev/null || echo none), $state" \
    default "$(dot_sandbox_setting || echo unknown)" agent "${SBX_AGENT:-none}"
  _sbx_rows writes "${SBX_WRITE[@]}"
  printf '%-11s %s\n' "" "a temporary directory of its own"
  _sbx_rows read-only ${SBX_PROTECT[@]+"${SBX_PROTECT[@]}"}
  _sbx_rows hidden "${SBX_HIDE[@]}"
  printf '%-11s %s\n' dropped "${SBX_DROPPED[*]:-no variables}" network "$net" \
    readable "everything else, with any secret kept there"
  return "$rc"
}

_sbx_usage() {
  _sbx_err "usage: agent-sandbox.sh [--agent BIN] [--workspace DIR] [--no-network] --show | -- CMD..."
  return 2
}

_sbx_main() {
  # shellcheck source=ai-roster.sh
  source "$_SBX_DIR/ai-roster.sh"
  while [[ "${1:-}" =~ ^--(agent|workspace|no-network)$ ]]; do
    case "$1" in
      --agent) SBX_AGENT="${2:-}" ;;
      --workspace) SBX_WS="${2:-}" ;;
      *) SBX_NET=off && set -- "" "$@" ;; # no value: one word fewer to drop
    esac
    shift 2 || break
  done
  if [[ "${1:-}" == --show ]]; then
    _sbx_show
  elif [[ "${1:-}" == -- && $# -gt 1 ]]; then
    _sbx_run "${@:2}"
  else
    _sbx_usage
  fi
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  _sbx_main "$@"
fi
