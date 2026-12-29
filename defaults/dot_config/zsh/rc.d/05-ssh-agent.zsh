# YubiKey FIDO2/U2F security key helper
if [[ -x /usr/lib/ssh/ssh-sk-helper ]]; then
  export SSH_SK_HELPER=/usr/lib/ssh/ssh-sk-helper
fi

# SSH agent: when no agent is set (interactive only), reuse one agent per
# host on a fixed socket, starting it only when that socket is not live.
# A bare `ssh-agent -s` here started, and leaked, a new agent in every
# shell. Agents started any other way are never touched.
# The socket is under the home, not in XDG_RUNTIME_DIR: a login may lack that
# variable, and systemd removes the directory at the last logout while the
# agent lives on. Both left an agent that no shell could find again.
_dotfiles_ssh_agent_answers() {
  # ssh-add exits 2 only when it cannot reach an agent.
  SSH_AUTH_SOCK="$1" ssh-add -l >/dev/null 2>&1
  (( $? != 2 ))
}
# Take $sock's lock into $lock, so that of tabs restored together one starts
# the agent; fails when an agent answers after all. In short steps, as zsh's
# own wait looks once a second. After 3 seconds, as on a disk that cannot
# lock, we go on without it.
_dotfiles_ssh_agent_lock() {
  local i
  if zmodload zsh/system zsh/zselect 2>/dev/null && { : >>"$sock.lock" } 2>/dev/null; then
    for i in {1..60}; do
      zsystem flock -t 0 -f lock "$sock.lock" 2>/dev/null && break
      _dotfiles_ssh_agent_answers "$sock" && return 1
      zselect -t 5
    done
  fi
  ! _dotfiles_ssh_agent_answers "$sock"
}
# Start an agent on the socket $1, unless another shell does it meanwhile, and
# use it. Fails, and says nothing, where no socket can be made.
_dotfiles_ssh_agent_start() {
  local sock="$1" lock started=0
  [[ -d "${sock:h}" ]] || mkdir -m 700 -p "${sock:h}" 2>/dev/null || return 1
  # Under /tmp somebody else can have made it, with an agent of their own.
  [[ "$sock" != /tmp/* || -O "${sock:h}" ]] || return 1
  if _dotfiles_ssh_agent_lock; then
    # A socket nothing answers on is left over from an agent that exited.
    [[ -S "$sock" ]] && rm -f -- "$sock"
    eval "$(ssh-agent -s -a "$sock" 2>/dev/null)" >/dev/null
    started=1
  fi
  [[ -z "$lock" ]] || zsystem flock -u "$lock"
  [[ -S "$sock" ]] || return 1
  export SSH_AUTH_SOCK="$sock"
  (( ! started )) || _dotfiles_ssh_agent_add_key
}
# Add default key with timeout guard (2s max) to prevent startup hangs.
# timeout(1) where installed; else perl's alarm, since macOS before 27
# ships no timeout(1) and the key was silently never added there. No
# output is kept: a child left behind must not hold the shell's stdout.
_dotfiles_ssh_agent_add_key() {
  [[ -f ~/.ssh/id_ed25519 ]] || return 0
  local -a add=(ssh-add)
  [[ "$OSTYPE" == darwin* ]] && add+=(--apple-use-keychain)
  if (( ${+commands[timeout]} )); then
    timeout 2 "${add[@]}" ~/.ssh/id_ed25519 >/dev/null 2>&1 || true
  else
    perl -e 'alarm shift; exec @ARGV or exit 127' 2 "${add[@]}" ~/.ssh/id_ed25519 >/dev/null 2>&1 || true
  fi
}
# The socket is in ~/.ssh, or in a private directory under /tmp: when the home
# cannot hold a socket (a network home, a Windows disk in WSL), and when its
# path is too long. A socket's path is capped at 104 bytes (macOS) or 108
# (Linux), and managed hosts can have long names, so the name is kept short.
_dotfiles_ssh_agent() {
  local host="${HOST%%.*}" sock
  local -a socks=("$HOME/.ssh/dotfiles-ssh-agent.${host[1,16]}.sock" "/tmp/dotfiles-ssh-$UID/agent.${host[1,16]}.sock")
  (( ${#socks[1]} <= 100 )) || shift socks
  for sock in "${socks[@]}"; do
    [[ "$sock" != /tmp/* || -O "${sock:h}" ]] || continue
    _dotfiles_ssh_agent_answers "$sock" || continue
    export SSH_AUTH_SOCK="$sock"
    return 0
  done
  for sock in "${socks[@]}"; do
    ! _dotfiles_ssh_agent_start "$sock" || return 0
  done
}

if [[ -o interactive ]] && [[ -z "$SSH_AUTH_SOCK" ]] && (( ${+commands[ssh-agent]} )); then
  _dotfiles_ssh_agent
fi
