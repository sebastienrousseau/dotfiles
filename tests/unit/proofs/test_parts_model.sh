#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# proofs/Dotfiles/Parts.lean: a check ends with 0 only when each of its parts
# was looked at and is good, or a warning. dot_parts_ok answers each set of
# parts, and then the real commands run from a copy of the tree in which each
# part is made to be what the row says.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"
source "$REPO_ROOT/lib/dot/parts.sh"

parts_row() {
  local good=no
  # shellcheck disable=SC2086 # the parts are words
  ! dot_parts_ok $1 || good=yes
  printf '%s\t%s\n' "$1" "$good"
}
test_start "parts_add_up_as_in_the_model"
proof_replay parts parts_row
good=no
! dot_parts_ok ok odd || good=yes
assert_equals "no" "$good" "a word that is no part is no success"

# on_row OFF: the parts whose commands dot reads, with OFF in the file.
SMALL="$WORK/small"
mkdir -p "$SMALL/lib/dot/data" "$WORK/config/dot"
: >"$SMALL/lib/dot/data/groups.txt"
for part in ai cli config fleet ui; do
  mkdir -p "$SMALL/plugins/$part" && : >"$SMALL/plugins/$part/commands.txt"
done
on_row() {
  local on
  # shellcheck disable=SC2086 # the names are words
  printf '%s\n' $1 >"$WORK/config/dot/parts-off"
  on="$(
    set --
    source "$REPO_ROOT/lib/dot/names.sh"
    XDG_CONFIG_HOME="$WORK/config" _dot_table_fragments "$SMALL"
    for f in "${_DOT_FRAGS[@]:1}"; do f="${f%/*}" && printf '%s ' "${f##*/}"; done
  )"
  printf '%s\t%s\n' "$1" "${on% }"
}
test_start "parts_are_on_and_off_as_in_the_model"
proof_replay parts-on on_row

# The tree that is looked at: what the commands need of a checkout.
TREE="$WORK/tree"
mkdir -p "$TREE"
(cd "$REPO_ROOT" && tar -cf - bin lib/dot plugins schemas scripts .chezmoiroot .well-known \
  defaults/.chezmoidata.toml defaults/dot_config/dotfiles) | tar -xf - -C "$TREE"
FILES="$TREE/defaults/dot_config/dotfiles"
cp -R "$FILES" "$WORK/files"
cp -R "$TREE/.well-known" "$WORK/cards"
cp "$REPO_ROOT/defaults/dot_config/claude/mcp_servers.json" "$WORK/servers"
REPO_ROOT="$TREE"

# broken FILE PART: FILE as it is (ok), one that does not parse (fail), or
# one that is not there (unknown).
broken() {
  case "$2" in
    fail) printf '{"a": ' >"$1" ;;
    unknown) rm -f "$1" ;;
  esac
}
# judge TOOL PART: a TOOL that finds nothing, finds a fault, or stops.
judge() {
  case "$2" in
    ok) sandbox_stub "$1" <<<'exit 0' ;;
    fail) sandbox_stub "$1" <<<'echo "scripts/a.sh:1:1: error: made up"; exit 1' ;;
    unknown) sandbox_stub "$1" <<<'exit 2' ;;
  esac
}
# chezmoi_says PART: nothing to change, a change, or no answer.
chezmoi_says() {
  case "$1" in
    ok) sandbox_stub chezmoi <<<'exit 0' ;;
    warn) sandbox_stub chezmoi <<<'[ "$1" != status ] || echo " M .zshrc"' ;;
    unknown) sandbox_stub chezmoi <<<'exit 1' ;;
  esac
}

scene_agent_status() {
  SANDBOX_ENV+=(AGENT_STATE_FILE="$WORK/mode")
  printf 'DOT_AGENT_PROFILE=ask\n' >"$WORK/mode"
  [[ "$1" == ok ]] || printf 'DOT_AGENT_PROFILE=no-such\n' >"$WORK/mode"
  [[ "$2" == ok ]] || chmod 000 "${WORK:?}/mode"
}
scene_agent_check() {
  broken "$FILES/agent-profiles.json" "$1"
  [[ "$1$2" != okfail ]] || printf '{"defaultProfile":"gone","profiles":{}}' >"$FILES/agent-profiles.json"
}
scene_agent_card_check() {
  [[ "$2" == ok ]] || printf '{"name":"x"}' >"$TREE/.well-known/agent.json"
  broken "$TREE/.well-known/agent-card.json" "$1"
}
# The sandbox is a program of the system: one that works, or one that stops.
scene_ai_check() {
  local tool works='exit 0'
  case "$1" in
    ok) sandbox_stub claude <<<'echo "1.2.3 (made up)"' ;;
    warn) sandbox_unstub claude ;;
    unknown) sandbox_stub claude <<<'exit 1' ;;
  esac
  [[ "$2" != fail ]] || works='exit 1'
  for tool in bwrap sandbox-exec; do sandbox_stub "$tool" <<<"$works"; done
  [[ "$2" != warn ]] || SANDBOX_ENV+=(DOT_AGENT_SANDBOX=off)
}
scene_cli_hook_status() {
  local part n=0 dir="$SANDBOX_HOME/.local/state/dot/cli/agents/claude"
  mkdir -p "$dir"
  for part in "$@"; do
    n=$((n + 1))
    printf '{"schema":"cli/agent-event.v1","time":"2026-12-29T00:00:0%sZ","agent":"claude","session":"s%s","state":"idle","event":"Stop","cwd":"/"}\n' \
      "$n" "$n" >"$dir/s$n.json"
    [[ "$part" == ok ]] || chmod 000 "${dir:?}/s$n.json"
  done
}
scene_config_status() { chezmoi_says "$1"; }
scene_fleet_status() { chezmoi_says "$1"; }
scene_config_check() {
  judge shellcheck "$1"
  judge shfmt "$2"
}
scene_mcp_check() {
  local servers="$SANDBOX_HOME/.config/claude/mcp_servers.json"
  mkdir -p "${servers%/*}"
  cp "$WORK/servers" "$servers"
  cp "$WORK/servers" "$SANDBOX_HOME/.claude.json"
  case "$1" in
    # A server that is reached without encryption.
    fail) printf '{"mcpServers":{"x":{"type":"http","url":"http://example.test/mcp"}}}' >"$servers" ;;
    unknown) printf '{' >"$servers" ;;
  esac
  [[ "$2" == ok ]] || printf '{' >"$FILES/mcp-policy.json"
  [[ "$3" == ok ]] || printf '{' >"$SANDBOX_HOME/.claude.json"
}
scene_secret_check() {
  : >"$TREE/.git"
  mkdir -p "$WORK/box"
  echo DEMO >"$WORK/box/index.txt"
  SANDBOX_ENV+=(DOTFILES_SECRETS_STRICT_MODE=1 DOTFILES_SECRETS_PROVIDER=pass DOT_SECRETS_HOME="$WORK/box")
  printf 'diff --git a/x b/x\n+++ b/x\n@@ -0,0 +1 @@\n+plain words\n' >"$WORK/staged"
  [[ "$2" == ok ]] || printf '+api_key = "made-up-value"\n' >>"$WORK/staged"
  [[ "$3" != fail ]] || printf '+found-in-the-store\n' >>"$WORK/staged"
  if [[ "$3" == unknown ]]; then sandbox_stub pass <<<'exit 1'; else sandbox_stub pass <<<'echo found-in-the-store'; fi
  if [[ "$1" == ok ]]; then
    sandbox_stub git <<<'case " $* " in *" --name-only "*) echo x ;; *) cat "$WORK/staged" ;; esac'
  else
    sandbox_stub git <<<'exit 128'
  fi
}
scene_system_icloud_status() {
  local part name=Documents
  : >"$WORK/hook"
  for part in "$2" "$3"; do
    case "$part" in
      ok) printf "echo \"[icloud-symlinks] OK   '%s': linked\"\n" "$name" ;;
      warn) printf "echo \"[icloud-symlinks] SKIP '%s': does not exist yet\"\n" "$name" ;;
      fail) printf "echo \"[icloud-symlinks] ERR  '%s': made up\"\n" "$name" ;;
    esac >>"$WORK/hook"
    name=Desktop
  done
  mkdir -p "$WORK/source"
  : >"$WORK/source/run_before_macos-icloud-symlinks.sh.tmpl"
  [[ "$1" == ok ]] || rm -f "$WORK/source/run_before_macos-icloud-symlinks.sh.tmpl"
  sandbox_stub chezmoi <<<'case "$1" in source-path) echo "$WORK/source" ;; execute-template) cat "$WORK/hook" ;; esac'
}

# command_row COMMAND PARTS SUCCESS: everything whole again, then the scene.
command_row() {
  local name="${1%% --*}" ended=no
  local -a parts words
  read -r -a parts <<<"$2"
  read -r -a words <<<"$1"
  rm -rf "${SANDBOX_HOME:?}" "${FILES:?}" "${TREE:?}/.well-known" "${TREE:?}/.git" "${WORK:?}/mode"
  mkdir -p "$SANDBOX_HOME"
  cp -R "$WORK/files" "$FILES"
  cp -R "$WORK/cards" "$TREE/.well-known"
  SANDBOX_ENV=(SHELL=/bin/sh)
  sandbox_stub chezmoi <<<'exit 0'
  "scene_${name// /_}" "${parts[@]}"
  sandbox_dot "${words[@]}"
  [[ "$RC" -ne 0 ]] || ended=yes
  [[ "$ended" == "$3" ]] || printf '    %s (%s) ended with %s: %s\n' "$1" "$2" "$RC" "$(tail -n 4 <<<"$OUT$ERR")" >&2
  # 1 is a fault, 3 is "not set up" (icloud). Any other is no answer of the
  # command: it stopped halfway, or did not run.
  [[ "$RC" -le 1 || "$RC" == 3 ]] || ended="stopped ($RC)"
  printf '%s\t%s\t%s\n' "$1" "$2" "$ended"
}
test_start "each_command_ends_as_its_parts_say"
if [[ "$(id -u)" == 0 ]]; then
  test_skip "root can read every file"
else
  proof_replay parts-commands command_row
fi

print_summary
