#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/security/firewall.sh on each system, with stub sudo and uname: it
# does nothing without DOTFILES_FIREWALL=1, then runs exactly the commands
# that deny incoming connections (and keep SSH open on Linux). --dry-run
# prints them and runs none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FIREWALL="$REPO_ROOT/scripts/security/firewall.sh"
WORK="$(mktemp -d -t dot-firewall.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
STUBS="$WORK/stubs"
mkdir -p "$STUBS" "$WORK/ufw"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\n' "$WORK/sudo.calls" >"$STUBS/sudo"
printf '#!/bin/sh\necho "$FAKE_OS"\n' >"$STUBS/uname"
printf '#!/bin/sh\nexit 0\n' >"$WORK/ufw/ufw"
chmod +x "$STUBS/sudo" "$STUBS/uname" "$WORK/ufw/ufw"
# The commands the script needs and no ufw, so its absence can be tested
# anywhere.
NO_UFW="$WORK/host"
mkdir -p "$NO_UFW"
for tool in bash sh cat grep dirname; do
  ln -s "$(type -P "$tool")" "$NO_UFW/$tool"
done

# firewall OS ENABLED [ARGS...]: run it as on OS; ENABLED is DOTFILES_FIREWALL.
# FW_PATH is the PATH after the stubs. Sets OUT, RC and CALLS.
FW_PATH="$WORK/ufw:$NO_UFW"
firewall() {
  local os="$1" enabled="$2"
  shift 2
  : >"$WORK/sudo.calls"
  RC=0
  OUT="$(env -u _DOT_PLATFORM_ID PATH="$STUBS:$FW_PATH" FAKE_OS="$os" _DOT_IS_WSL=1 \
    DOTFILES_FIREWALL="$enabled" NO_COLOR=1 bash "$FIREWALL" "$@" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$WORK/sudo.calls")"
}

UFW_CALLS="ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw --force enable"

test_start "off_unless_asked_for"
for value in "" 0 yes; do
  firewall Linux "$value"
  assert_equals "1" "$RC" "DOTFILES_FIREWALL='$value' exits 1"
  assert_contains "disabled by default" "$OUT" "says why"
  assert_empty "$CALLS" "and runs nothing as root"
done

test_start "linux_configures_ufw"
firewall Linux 1
assert_equals "0" "$RC" "exits 0"
assert_equals "$UFW_CALLS" "$CALLS" "denies incoming, allows outgoing and SSH, then enables"

test_start "linux_without_ufw"
FW_PATH="$NO_UFW"
firewall Linux 1
assert_equals "1" "$RC" "exits 1"
assert_contains "not installed" "$OUT" "says why"
assert_empty "$CALLS" "and runs nothing as root"
FW_PATH="$WORK/ufw:$NO_UFW"

test_start "macos_configures_the_application_firewall"
firewall Darwin 1
assert_equals "0" "$RC" "exits 0"
bin=/usr/libexec/ApplicationFirewall/socketfilterfw
assert_equals "$bin --setglobalstate on
$bin --setallowsigned on
$bin --setallowsignedapp on
$bin --setstealthmode on" "$CALLS" "on, signed applications allowed, stealth mode"

test_start "dry_run_prints_and_runs_nothing"
for flag in --dry-run -n; do
  firewall Linux "" "$flag"
  assert_equals "0" "$RC" "$flag exits 0 without DOTFILES_FIREWALL"
  assert_contains "sudo ufw default deny incoming" "$OUT" "$flag shows the commands"
  assert_empty "$CALLS" "$flag runs none"
done

test_start "another_system_is_refused"
firewall Plan9 1
assert_equals "1" "$RC" "exits 1"
assert_contains "Unsupported OS" "$OUT" "says why"
assert_empty "$CALLS" "and runs nothing as root"

print_summary
