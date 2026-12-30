#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# lib/dot/fleet-hosts.sh, the SDK file dot fleet and dot ai share: the
# hosts in fleet.toml, the checks a host passes before any connection, each
# host's agents, and the one SSH call.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$REPO_ROOT/lib/dot/fleet-hosts.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-fleet-hosts.XXXXXX")"
WORK="$(cd "$WORK" && pwd)" # with one / where a Mac's TMPDIR leaves two: fish writes $HOME so
trap 'rm -rf "$WORK"' EXIT
export DOTFILES_FLEET_HOSTS="$WORK/fleet.toml"

test_start "no_hosts_file_is_no_hosts"
assert_equals "$WORK/fleet.toml" "$(fleet_hosts_file)" "the file DOTFILES_FLEET_HOSTS names"
assert_equals "" "$(fleet_hosts)" "nothing"
assert_equals "" "$(fleet_agents alpha)" "and no agents"

cat >"$WORK/fleet.toml" <<'EOF'
agents = ["claude", "codex"]

[hosts.alpha]
ssh = "u@alpha.test"
profile = "workstation"

[hosts.beta]
ssh = "u@beta.test:2222"
agents = [ "gemini" ]

[other]
agents = ["never"]
EOF

test_start "hosts_in_file_order"
assert_equals "alpha	u@alpha.test	workstation
beta	u@beta.test:2222	" "$(fleet_hosts)" "name, target, profile"

test_start "agents_default_and_per_host"
assert_equals "claude codex" "$(fleet_agents alpha)" "the file's default"
assert_equals "gemini" "$(fleet_agents beta)" "a host's own list"
assert_equals "claude codex" "$(fleet_agents nobody)" "a host with none says nothing of its own"
printf '[hosts.alpha]\nagents = ["claude"]\n' >"$WORK/only-host.toml"
assert_equals "claude|" "$(DOTFILES_FLEET_HOSTS="$WORK/only-host.toml" fleet_agents alpha)|$(DOTFILES_FLEET_HOSTS="$WORK/only-host.toml" fleet_agents beta)" \
  "no default: only the host that names some"

test_start "agent_names_are_plain_ids"
for bad in 'claude; rm -rf ~' '1claude' 'Claude' 'a$(id)'; do
  printf 'agents = ["%s"]\n' "$bad" >"$WORK/bad.toml"
  RC=0
  out="$(DOTFILES_FLEET_HOSTS="$WORK/bad.toml" fleet_agents alpha)" || RC=$?
  assert_equals "1" "$RC" "$bad: refused"
  assert_contains "invalid agent name" "$out" "$bad: says why"
done

test_start "host_checks"
assert_true "fleet_host_check alpha u@alpha.test:22 >/dev/null" "a plain name and target pass"
for pair in ".hidden|u@a" "a/b|u@a" "a;b|u@a" "alpha|-oProxyCommand=x" "alpha|u@a;id" "alpha|u@a b"; do
  RC=0
  out="$(fleet_host_check "${pair%%|*}" "${pair#*|}")" || RC=$?
  assert_equals "1" "$RC" "'$pair': refused"
  assert_contains "invalid" "$out" "'$pair': says why"
done

test_start "one_ssh_call"
mkdir -p "$WORK/bin"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s/argv"\ncat >"%s/stdin"\nexit 7\n' "$WORK" "$WORK" >"$WORK/bin/ssh"
chmod +x "$WORK/bin/ssh"
RC=0
printf 'in' | PATH="$WORK/bin:$PATH" DOT_FLEET_CONNECT_TIMEOUT=3 fleet_ssh u@alpha.test uptime || RC=$?
assert_equals "7" "$RC" "ssh's status"
assert_equals "-o
BatchMode=yes
-o
ConnectTimeout=3
-o
ServerAliveInterval=15
-o
ServerAliveCountMax=3
-o
StrictHostKeyChecking=accept-new
--
u@alpha.test
export PATH=\"\$HOME/.local/bin:\$PATH\"; uptime" "$(cat "$WORK/argv")" "batch mode, the timeout, accept-new, -- before the target"
assert_equals "in" "$(cat "$WORK/stdin")" "the caller's stdin"

# A host: ssh hands the command to the login shell, with the system's PATH.
# zsh reads .zshenv, but .bashrc leaves a shell with no terminal alone, and
# macOS's bash does not read it. Graphviz has a program named dot too.
mkdir -p "$WORK/a host/.local/bin" "$WORK/bare" "$WORK/system" "$WORK/graphviz"
cp "$REPO_ROOT/defaults/dot_bashrc" "$WORK/a host/.bashrc"
dot_that_says() { # dot_that_says FILE VERSION
  printf '#!/bin/sh\n[ "$*" != --version ] || { echo "%s"; exit 0; }\ncat\nfor a; do printf "<%%s>" "$a"; done\necho\n' "$2" >"$1"
  chmod +x "$1"
}
dot_that_says "$WORK/a host/.local/bin/dot" "dot 0.2.581"
dot_that_says "$WORK/graphviz/dot" "dot - graphviz version 14.0.2 (0)"
for tool in sh cat env bash zsh fish; do
  ! command -v "$tool" >/dev/null 2>&1 || ln -s "$(command -v "$tool")" "$WORK/system/$tool"
done
# host SHELL HOME PATH COMMAND: fleet_ssh to that host; OUT and RC.
host() {
  printf '#!/bin/sh\nfor c; do :; done\nexec env -i HOME="%s" PATH="%s" "%s" -c "$c"\n' \
    "$2" "$3" "$WORK/system/$1" >"$WORK/bin/ssh"
  RC=0
  # Not from the repository: a Mac's fish starts mise, which does not trust its mise.toml.
  OUT="$(cd "$WORK" && printf 'in ' | PATH="$WORK/bin:$PATH" fleet_ssh u@alpha.test "$4" 2>&1)" || RC=$?
}

NONE="dot is not installed on this host"
for shell in sh bash zsh fish; do
  [[ -e "$WORK/system/$shell" ]] || continue
  test_start "a_host_whose_shell_is_$shell"
  host "$shell" "$WORK/a host" "$WORK/graphviz:$WORK/system" 'dot ai check'
  assert_equals "0|in <ai><check>" "$RC|$OUT" "its own dot runs, not Graphviz's, with the caller's stdin"
  host "$shell" "$WORK/a host" "$WORK/graphviz:$WORK/system" "dot a 'b  c' \"d'e\" '\$HOME' \"\$HOME\" && dot '*' ';'"
  assert_equals "0|in <a><b  c><d'e><\$HOME><$WORK/a host>
<*><;>" "$RC|$OUT" "each word arrives as it was written"
  host "$shell" "$WORK/bare" "$WORK/system" 'dot config update && dot doctor'
  assert_equals "127|$NONE" "$RC|$OUT" "with no dot it says so"
  host "$shell" "$WORK/bare" "$WORK/graphviz:$WORK/system" 'dot doctor; true'
  assert_equals "127|$NONE: $WORK/graphviz/dot is another program" "$RC|$OUT" "Graphviz's dot is not run"
  host "$shell" "$WORK/bare" "$WORK/system" 'echo "up  1 day"; exit 3'
  assert_equals "3|up  1 day" "$RC|$OUT" "a command without dot needs none"
done

test_start "a_dot_elsewhere_and_an_old_one_count"
mkdir "$WORK/package"
dot_that_says "$WORK/package/dot" "dot 0.2.581"
host sh "$WORK/bare" "$WORK/package:$WORK/system" 'dot doctor'
assert_equals "0|in <doctor>" "$RC|$OUT" "from a system package"
dot_that_says "$WORK/package/dot" "  Version    .dotfiles 0.2.538"
host sh "$WORK/bare" "$WORK/package:$WORK/system" 'dot doctor'
assert_equals "0|in <doctor>" "$RC|$OUT" "a release that answered with its banner"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
