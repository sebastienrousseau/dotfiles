#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot security status` and `dot security firewall|telemetry|dns|lock|usb
# show` (plugins/security/libexec/settings-show.sh, settings.sh): for each setting a machine where it is
# on, one where it is off, and one where it cannot be read, which is unknown
# and never a pass. Every system tool is a stub; what has none is missing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"

ETC="$WORK/etc"
mkdir -p "$ETC/ufw" "$ETC/default"
platform() { SANDBOX_ENV=(_DOT_PLATFORM_ID="$1" DOT_ETC="$ETC" DOT_SOCKETFILTERFW="$STUBS/socketfilterfw" XDG_CURRENT_DESKTOP="${2:-}"); }

# verdict SETTING STATUS TEXT MESSAGE: what `show` says as JSON, and that its
# exit code goes with it.
verdict() {
  local want=1
  [[ "$2" != pass ]] || want=0
  sandbox_dot security "$1" show --json
  assert_equals "valid" "$(sandbox_valid security-status.v1.schema.json)" "$4: valid"
  assert_equals "$1 $2 $want" "$(jq -r '.controls[0] | "\(.name) \(.status)"' <<<"$OUT") $RC" "$4"
  assert_contains "$3" "$(jq -r '.controls[0].detail' <<<"$OUT")" "$4: says why"
}
# units NAME=STATE...: systemctl show for these units; any other is not found.
units() {
  printf '%s\n' "$@" >"$WORK/units"
  sandbox_stub systemctl <<'EOF'
for unit; do :; done
case "$(sed -n "s/^$unit=//p" "$WORK/units")" in
  active) echo LoadState=loaded; echo ActiveState=active; echo UnitFileState=enabled ;;
  enabled) echo LoadState=loaded; echo ActiveState=inactive; echo UnitFileState=enabled ;;
  off) echo LoadState=loaded; echo ActiveState=inactive; echo UnitFileState=disabled ;;
  *) echo LoadState=not-found; echo ActiveState=inactive; echo UnitFileState= ;;
esac
EOF
}

platform linux
test_start "firewall_linux"
verdict firewall unknown "need root" "no firewall tool and no systemd"
units ufw.service=active
printf 'ENABLED=yes\n' >"$ETC/ufw/ufw.conf"
printf 'DEFAULT_INPUT_POLICY="DROP"\n' >"$ETC/default/ufw"
verdict firewall pass "refuses incoming" "ufw on"
printf 'DEFAULT_INPUT_POLICY="ACCEPT"\n' >"$ETC/default/ufw"
verdict firewall fail "lets incoming connections in" "ufw on and open"
rm -f "${ETC:?}/default/ufw"
verdict firewall unknown "needs root" "ufw on, its policy unreadable"
printf 'ENABLED=no\n' >"$ETC/ufw/ufw.conf"
verdict firewall fail "installed but off" "ufw off, though its unit is active"
units ufw.service=active nftables.service=active
verdict firewall unknown "nftables.service loaded rules" "other rules"
units ufw.service=off
printf 'ENABLED=yes\n' >"$ETC/ufw/ufw.conf"
verdict firewall fail "not running" "ufw enabled, its rules not loaded"
rm -f "${ETC:?}/ufw/ufw.conf"
for zone in public trusted; do
  sandbox_stub firewall-cmd <<EOF
[ "\$1" = --state ] && echo running || echo $zone
EOF
  [[ $zone == public ]] && verdict firewall pass "with public" "firewalld" ||
    verdict firewall fail "lets everything in" "firewalld with the trusted zone"
done
sandbox_unstub firewall-cmd systemctl

test_start "telemetry_linux"
verdict telemetry unknown "systemd did not answer" "no systemd"
units
verdict telemetry pass "not installed" "no reporter"
units whoopsie.service=off apport.service=off
verdict telemetry pass "are off" "reporters off"
units whoopsie.service=enabled apport.service=active
verdict telemetry fail "whoopsie apport" "reporters on"
units popularity-contest.timer=off
printf 'PARTICIPATE="yes"\n' >"$ETC/popularity-contest.conf"
verdict telemetry fail "popularity-contest" "popularity-contest takes part"
sandbox_unstub systemctl

# resolved MODE GLOBAL LINK: systemd-resolved, with servers on the link only.
resolved() {
  sandbox_stub resolvectl <<EOF
cat <<'OUT'
Global
         Protocols: -LLMNR $2 DNSSEC=no/unsupported
  resolv.conf mode: $1
Fallback DNS Servers: 9.9.9.9

Link 2 (eth0)
    Current Scopes: DNS
         Protocols: +DefaultRoute $3 DNSSEC=no/unsupported
Current DNS Server: 192.0.2.1
       DNS Servers: 192.0.2.1

Link 3 (eth1)
    Current Scopes: none
         Protocols: -DefaultRoute -DNSOverTLS DNSSEC=no/unsupported
OUT
EOF
}
test_start "dns_linux"
verdict dns unknown "no name server" "nothing to read"
printf 'nameserver 192.0.2.1\n' >"$ETC/resolv.conf"
verdict dns fail "192.0.2.1 in plain DNS" "a plain server"
printf 'nameserver 127.0.0.1\n' >"$ETC/resolv.conf"
verdict dns unknown "a resolver on this machine" "a local resolver"
printf 'nameserver 127.0.0.53\n' >"$ETC/resolv.conf"
resolved stub -DNSOverTLS +DNSOverTLS
verdict dns pass "over TLS only" "the link that has servers uses TLS"
resolved stub +DNSOverTLS -DNSOverTLS
verdict dns fail "asks in plain DNS" "that link does not, whatever the default"
resolved foreign -DNSOverTLS DNSOverTLS=opportunistic
verdict dns fail "falls back" "TLS when it can"
resolved stub "" ""
verdict dns unknown "did not say" "a resolved that does not say"
printf 'nameserver 192.0.2.7\n' >"$ETC/resolv.conf"
resolved foreign +DNSOverTLS +DNSOverTLS
verdict dns fail "192.0.2.7 in plain DNS" "programs that go past resolved"

# gnome KEY=VALUE...: gsettings answers.
gnome() {
  printf '%s\n' "$@" >"$WORK/gnome"
  sandbox_stub gsettings <<'EOF'
grep "^$3=" "$WORK/gnome" | sed 's/^[^=]*=//' | grep . || { echo "No such schema" >&2; exit 1; }
EOF
}
test_start "lock_and_usb_linux"
platform linux ubuntu:GNOME
verdict lock unknown "gsettings is not installed" "no gsettings"
verdict usb unknown "gsettings is not installed" "no gsettings"
gnome lock-enabled=true "idle-delay=uint32 300" "lock-delay=uint32 0" automount=false automount-open=false
verdict lock pass "after 300 seconds" "locks in five minutes"
verdict usb pass "not mounted" "no automount"
gnome lock-enabled=true "idle-delay=uint32 900" "lock-delay=uint32 0" automount=true automount-open=false
verdict lock fail "after 900 seconds" "locks too late"
verdict usb fail "are mounted" "automount"
gnome lock-enabled=true "idle-delay=uint32 0" "lock-delay=uint32 0"
verdict lock fail "never blanks" "never idle"
verdict usb unknown "could not be read" "a schema that is not there"
gnome lock-enabled=false "idle-delay=uint32 300" "lock-delay=uint32 0"
verdict lock fail "does not lock" "lock off"
platform linux KDE
verdict lock unknown "this desktop is KDE" "settings another desktop ignores"
platform linux
verdict usb unknown "no desktop session" "over ssh"

platform macos
test_start "macos_with_no_tools"
for setting in firewall telemetry dns lock usb; do
  verdict "$setting" unknown "macOS" "$setting with no tool"
done

test_start "macos"
sandbox_stub socketfilterfw <<'EOF'
case "$1" in
  --getglobalstate) echo "Firewall is enabled. (State = 1)" ;;
  --getstealthmode) echo "Firewall stealth mode is on" ;;
esac
EOF
verdict firewall pass "with stealth mode" "firewall on"
sandbox_stub socketfilterfw <<'EOF'
echo "Firewall is disabled. (State = 0)"
EOF
verdict firewall fail "is off" "firewall off"
sandbox_stub defaults <<'EOF'
for key; do :; done
sed -n "s/^$key=//p" "$WORK/defaults" | grep .
EOF
printf 'AutoSubmit=0\nThirdPartyDataSubmit=0\nidleTime=300\n' >"$WORK/defaults"
verdict telemetry pass "sends no analytics" "analytics off"
printf 'AutoSubmit=1\nThirdPartyDataSubmit=0\nidleTime=1200\n' >"$WORK/defaults"
verdict telemetry fail "AutoSubmit" "analytics on"
sandbox_stub sysadminctl <<'EOF'
echo "2026-01-01 10:00:00.000 sysadminctl[1:2] screenLock delay is immediate" >&2
EOF
verdict lock fail "after 1200 seconds" "locks after twenty minutes"
printf 'idleTime=300\n' >"$WORK/defaults"
verdict lock pass "after 300 seconds" "locks after five"
: >"$WORK/defaults"
verdict lock unknown "macOS's default" "a time it does not say"
sandbox_stub sysadminctl <<'EOF'
echo "2026-01-01 10:00:00.000 sysadminctl[1:2] screenLock is off" >&2
EOF
verdict lock fail "does not ask" "no password asked"
sandbox_stub scutil <<'EOF'
printf '  nameserver[0] : 192.0.2.1\n  nameserver[0] : 192.0.2.1\n'
EOF
verdict dns unknown "does not say" "macOS never says"
assert_equals "192.0.2.1" "$(jq -r '.controls[0].values.servers' <<<"$OUT")" "but its servers are shown, each once"

test_start "status_shows_every_setting"
sandbox_stub fdesetup <<'EOF'
echo "FileVault is On."
EOF
sandbox_dot security status --json
assert_equals "1" "$RC" "one that is not a pass is exit 1"
assert_equals "valid" "$(sandbox_valid security-status.v1.schema.json)" "valid"
assert_equals "firewall telemetry dns lock usb disk" "$(jq -r '[.controls[].name] | join(" ")' <<<"$OUT")" "all six"
assert_equals "pass" "$(jq -r '.controls[5].status' <<<"$OUT")" "with the disk"
sandbox_dot security
assert_equals "1" "$RC" "dot security alone is the status"
assert_contains "the macOS firewall is off" "$OUT" "as rows"
assert_contains "unknown: macOS does not say whether DNS is encrypted" "$OUT" "an unknown says so"

test_start "a_system_dot_does_not_know"
platform bsd
verdict firewall unknown "macOS and Linux only" "bsd"

test_start "refusals"
sandbox_dot security firewall show extra
assert_equals "64" "$RC" "an argument it does not take"
sandbox_dot security status --frob
assert_equals "64" "$RC" "an option it does not have"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
