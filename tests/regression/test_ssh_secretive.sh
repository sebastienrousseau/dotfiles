#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# Regression: a Secretive (Secure Enclave) SSH key on macOS.
# Regression for: 65063507
# Why: once ~/.ssh/secretive.pub exists, ssh, the shells and git signing
# must all reach Secretive's agent; until it exists nothing may change.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

# A short base path: the agent socket path below must fit the 104-byte
# Unix socket limit on macOS.
SW="$(mktemp -d /tmp/ssec.XXXXXX)"
trap 'rm -rf "$SW"' EXIT
H="$SW/home"
SOCK_DIR="$H/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data"
SOCK="$SOCK_DIR/socket.ssh"
mkdir -p "$H/.ssh" "$SOCK_DIR"
printf '{"data":{"git_name":"Fixture User","git_email":"fixture@example.invalid","git_signingkey":"~/.ssh/id_ed25519.pub","git_signingformat":"ssh","profile":"laptop","theme":"tokyonight-night"}}' >"$SW/chezmoi.json"
SS_CHEZMOI="$(command -v chezmoi 2>/dev/null || true)"

# ss_render <template> <out> [config]: render with fixture data and HOME.
ss_render() {
  [[ -n "$SS_CHEZMOI" ]] || return 1
  env -i HOME="$H" PATH="/usr/bin:/bin" "$SS_CHEZMOI" \
    --config "${3:-$SW/chezmoi.json}" --source "$REPO_ROOT/defaults" \
    --destination "$H" --cache "$SW/cache" --persistent-state "$SW/state.boltdb" \
    execute-template <"$1" >"$2" 2>"$2.err"
}
ss_skip() {
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST (skipped: $1)"
}
# ss_key on|off: create or remove the Secretive public key and agent socket.
# ss_key on|off|sock|pub: both, neither, only the agent socket, only the key.
ss_key() {
  rm -f "$H/.ssh/secretive.pub" "$SOCK"
  if [[ "$1" == on || "$1" == pub ]]; then
    printf 'ecdsa-sha2-nistp256 AAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTY= fixture\n' >"$H/.ssh/secretive.pub"
  fi
  if [[ "$1" == on || "$1" == sock ]]; then
    python3 -c 'import socket,sys; socket.socket(socket.AF_UNIX).bind(sys.argv[1])' "$SOCK"
  fi
  return 0
}
ss_sshcfg() { ssh -G -F "$1" any-host.example.invalid 2>/dev/null; }
ss_gitkey() { GIT_CONFIG_GLOBAL=/dev/null git config -f "$1" --get user.signingkey 2>/dev/null || true; }

SSH_TMPL="$REPO_ROOT/defaults/private_dot_ssh/private_config.tmpl"
GIT_TMPL="$REPO_ROOT/defaults/modify_dot_gitconfig"
HAVE_SSH=0
command -v ssh >/dev/null 2>&1 && HAVE_SSH=1

# ── ssh config ────────────────────────────────────────────────
ss_key off
test_start "ssh_config_without_secretive_uses_default_agent"
if [[ $HAVE_SSH -eq 0 ]]; then
  ss_skip "ssh not installed"
elif ! ss_render "$SSH_TMPL" "$SW/ssh_off"; then
  ss_skip "chezmoi not installed"
else
  assert_false 'ss_sshcfg "$SW/ssh_off" | grep -q "^identityagent "' "no IdentityAgent without a Secretive key"
fi

ss_key on
test_start "ssh_config_with_secretive_uses_its_agent"
if [[ $HAVE_SSH -eq 0 ]]; then
  ss_skip "ssh not installed"
elif ! ss_render "$SSH_TMPL" "$SW/ssh_on"; then
  ss_skip "chezmoi not installed"
else
  # ssh -G expands ~ from the passwd entry, not $HOME: compare the tail.
  ss_agent="$(ss_sshcfg "$SW/ssh_on" | sed -n 's/^identityagent //p')"
  assert_true '[[ "$ss_agent" == */Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh ]]' \
    "ssh talks to Secretive's agent (got $ss_agent)"
  test_start "ssh_config_with_secretive_offers_it_first"
  assert_equals "~/.ssh/secretive.pub ~/.ssh/id_ed25519 " \
    "$(ss_sshcfg "$SW/ssh_on" | sed -n 's/^identityfile //p' | tr '\n' ' ')" \
    "the Secure Enclave key first, the file key after it"
fi

# ── git signing ───────────────────────────────────────────────
ss_key off
test_start "gitconfig_without_secretive_keeps_signing_key"
if ! ss_render "$GIT_TMPL" "$SW/git_off"; then ss_skip "chezmoi not installed"; else
  assert_equals "~/.ssh/id_ed25519.pub" "$(ss_gitkey "$SW/git_off")" "the configured default key signs"
fi

ss_key on
test_start "gitconfig_with_secretive_signs_with_it"
if ! ss_render "$GIT_TMPL" "$SW/git_on"; then ss_skip "chezmoi not installed"; else
  assert_equals "~/.ssh/secretive.pub" "$(ss_gitkey "$SW/git_on")" "the default key is replaced by the Secretive key"
fi

test_start "gitconfig_explicit_signing_key_wins"
sed 's#"git_signingkey":"~/.ssh/id_ed25519.pub"#"git_signingkey":"~/.ssh/work_signing.pub"#' "$SW/chezmoi.json" >"$SW/chezmoi-custom.json"
if ! ss_render "$GIT_TMPL" "$SW/git_custom" "$SW/chezmoi-custom.json"; then ss_skip "chezmoi not installed"; else
  assert_equals "~/.ssh/work_signing.pub" "$(ss_gitkey "$SW/git_custom")" "an explicitly chosen key is kept"
fi

# ── shells ────────────────────────────────────────────────────
# ss_shell_sock <shell> <file>: SSH_AUTH_SOCK after sourcing <file>, starting
# from a launchd-style agent socket like macOS sets.
ss_shell_sock() {
  env -i HOME="$H" PATH="/usr/bin:/bin" SSH_AUTH_SOCK=/private/tmp/launchd-agent/Listeners \
    "$1" -c 'source "$1" >/dev/null 2>&1; printf "%s" "$SSH_AUTH_SOCK"' _ "$2"
}
for ss_sh in zsh bash; do
  case $ss_sh in zsh) ss_rc="$REPO_ROOT/defaults/dot_zshenv" ;; bash) ss_rc="$REPO_ROOT/defaults/dot_bashrc" ;; esac
  ss_key off
  test_start "${ss_sh}_without_secretive_keeps_agent"
  if ! command -v "$ss_sh" >/dev/null 2>&1; then ss_skip "$ss_sh not installed"; else
    assert_equals "/private/tmp/launchd-agent/Listeners" "$(ss_shell_sock "$ss_sh" "$ss_rc")" \
      "$ss_sh leaves SSH_AUTH_SOCK alone without a Secretive key"
  fi
  # Both are required: Secretive running without a key set up, or a key
  # file left behind without the agent, must not move SSH_AUTH_SOCK.
  for ss_half in sock pub; do
    ss_key "$ss_half"
    test_start "${ss_sh}_${ss_half}_only_keeps_agent"
    if ! command -v "$ss_sh" >/dev/null 2>&1; then ss_skip "$ss_sh not installed"; else
      assert_equals "/private/tmp/launchd-agent/Listeners" "$(ss_shell_sock "$ss_sh" "$ss_rc")" \
        "$ss_sh keeps SSH_AUTH_SOCK with only the $ss_half present"
    fi
  done
  ss_key on
  test_start "${ss_sh}_with_secretive_uses_its_agent"
  if ! command -v "$ss_sh" >/dev/null 2>&1; then ss_skip "$ss_sh not installed"; else
    assert_equals "$SOCK" "$(ss_shell_sock "$ss_sh" "$ss_rc")" \
      "$ss_sh points SSH_AUTH_SOCK at Secretive, so git signing reaches the key"
  fi
done

# ss_fish_sock: SSH_AUTH_SOCK after sourcing the rendered fish config.
ss_fish_sock() {
  env -i HOME="$H" PATH="/usr/bin:/bin:$(dirname "$(command -v fish)")" \
    SSH_AUTH_SOCK=/private/tmp/launchd-agent/Listeners \
    fish --no-config -c "source $SW/config.fish >/dev/null 2>&1; printf '%s' \$SSH_AUTH_SOCK"
}
SS_FISH=0
if command -v fish >/dev/null 2>&1 && ss_render "$REPO_ROOT/defaults/dot_config/fish/config.fish.tmpl" "$SW/config.fish"; then
  SS_FISH=1
fi
for ss_half in sock pub; do
  ss_key "$ss_half"
  test_start "fish_${ss_half}_only_keeps_agent"
  if [[ $SS_FISH -eq 0 ]]; then ss_skip "fish or chezmoi not installed"; else
    assert_equals "/private/tmp/launchd-agent/Listeners" "$(ss_fish_sock)" \
      "fish keeps SSH_AUTH_SOCK with only the $ss_half present"
  fi
done
ss_key on
test_start "fish_with_secretive_uses_its_agent"
if [[ $SS_FISH -eq 0 ]]; then ss_skip "fish or chezmoi not installed"; else
  assert_equals "$SOCK" "$(ss_fish_sock)" "fish points SSH_AUTH_SOCK at Secretive"
fi

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
