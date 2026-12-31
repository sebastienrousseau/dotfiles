#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# plugins/security/libexec/firewall.sh on each system, with stub sudo and uname: it
# does nothing without DOTFILES_FIREWALL=1, then runs exactly the commands
# that deny incoming connections (and keep SSH open on Linux). --dry-run
# prints them and runs none.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FIREWALL="$REPO_ROOT/plugins/security/libexec/firewall.sh"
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
for tool in bash sh cat grep dirname awk sed tail tr; do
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
    DOT_ETC="$WORK/settings" DOT_SOCKETFILTERFW="$WORK/socketfilterfw" \
    DOTFILES_FIREWALL="$enabled" NO_COLOR=1 bash "$FIREWALL" "$@" 2>&1 </dev/null)" || RC=$?
  CALLS="$(cat "$WORK/sudo.calls")"
}

# reads STATE: what is read back: on, off, or nothing.
reads() {
  mkdir -p "$WORK/settings/ufw" "$WORK/settings/default"
  rm -f "${WORK:?}/settings/ufw/ufw.conf" "${STUBS:?}/systemctl" "${WORK:?}/socketfilterfw"
  [[ "$1" != nothing ]] || return 0
  printf 'ENABLED=%s\n' "$([[ "$1" == on ]] && echo yes || echo no)" >"$WORK/settings/ufw/ufw.conf"
  printf 'DEFAULT_INPUT_POLICY="DROP"\n' >"$WORK/settings/default/ufw"
  printf '#!/bin/sh\nprintf "LoadState=loaded\\nActiveState=%s\\nUnitFileState=enabled\\n"\n' \
    "$([[ "$1" == on ]] && echo active || echo inactive)" >"$STUBS/systemctl"
  printf '#!/bin/sh\necho "Firewall is %s"\n' "$([[ "$1" == on ]] && echo enabled || echo disabled)" >"$WORK/socketfilterfw"
  chmod +x "${STUBS:?}/systemctl" "${WORK:?}/socketfilterfw"
}
reads on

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

test_start "what_did_not_take_is_said"
for os in Linux Darwin; do
  reads off
  firewall "$os" 1
  assert_equals "1" "$RC" "$os: off after all exits 1"
  assert_contains "Not set" "$OUT" "$os: and says so"
  reads nothing
  firewall "$os" 1
  assert_equals "0" "$RC" "$os: a setting that cannot be read is no failure"
  assert_contains "Not confirmed" "$OUT" "$os: but it is not called set"
done
reads on
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\nexit 1\n' "$WORK/sudo.calls" >"$STUBS/sudo"
firewall Linux 1
assert_equals "1|ufw default deny incoming" "$RC|$CALLS" "nothing is switched on after a step that failed"
assert_contains "stopped at 'sudo ufw default deny incoming'" "$OUT" "and the step is named"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >>"%s"\n' "$WORK/sudo.calls" >"$STUBS/sudo"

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
