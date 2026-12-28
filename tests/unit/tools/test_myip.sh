#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# myip: the public address from the first service that answers, the local one
# from whatever tool the system has, as text and as JSON. curl and the
# network tools are stubs.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

MYIP="$REPO_ROOT/defaults/dot_local/bin/executable_myip"
WORK="$(mktemp -d -t dot-myip.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/base" "$WORK/ip" "$WORK/ifconfig" "$WORK/hostname"
for tool in awk bash cat grep head; do
  ln -s "$(type -P "$tool")" "$WORK/base/$tool"
done
# curl: only the service named in $ANSWERS answers.
cat >"$WORK/base/curl" <<EOF
#!/usr/bin/env bash
echo "\$*" >>"$WORK/calls"
[[ "\$*" == *"\${ANSWERS:-}" ]] && echo 203.0.113.7
EOF
cat >"$WORK/ip/ip" <<'EOF'
#!/bin/sh
[ -z "$OFFLINE" ] || exit 2
echo "1.0.0.0 ${ROUTE:-via 192.0.2.1 dev eth0} src 192.0.2.10 uid 1000"
EOF
cat >"$WORK/ifconfig/ifconfig" <<'EOF'
#!/bin/sh
printf 'lo0: flags=8049\n\tinet 127.0.0.1 netmask 0xff000000\n'
[ -z "$OFFLINE" ] || exit 0
printf 'en0: flags=8863\n\tinet 192.0.2.20 netmask 0xffffff00 broadcast 192.0.2.255\n'
EOF
cat >"$WORK/hostname/hostname" <<'EOF'
#!/bin/sh
[ -z "$OFFLINE" ] || exit 1
echo "192.0.2.30 198.51.100.1"
EOF
chmod +x "$WORK/base/curl" "$WORK/ip/ip" "$WORK/ifconfig/ifconfig" "$WORK/hostname/hostname"

# myip TOOL SERVICE ARGS...: sets OUT, RC and CALLS (the services asked).
# $OFFLINE leaves the tool without an address.
myip() {
  local tool="$1" answers="$2"
  shift 2
  : >"$WORK/calls"
  RC=0
  OUT="$(PATH="$WORK/$tool:$WORK/base" OFFLINE="${OFFLINE:-}" ANSWERS="$answers" bash "$MYIP" "$@" 2>&1)" || RC=$?
  CALLS="$(awk '{print $NF}' "$WORK/calls" | paste -sd' ' -)"
}

test_start "both_addresses"
myip ip https://api.ipify.org
assert_equals "Public IP:  203.0.113.7
Local IP:   192.0.2.10" "$OUT" "as text"
assert_equals "https://api.ipify.org" "$CALLS" "one service is enough"
myip ip https://api.ipify.org --json
assert_equals '{"public": "203.0.113.7", "local": "192.0.2.10"}' "$OUT" "as JSON"

# The seventh word was printed: the address only behind a gateway.
export ROUTE="dev tun0"
myip ip https://api.ipify.org
unset ROUTE
assert_contains "Local IP:   192.0.2.10" "$OUT" "on a route without a gateway, such as a VPN"

test_start "the_next_service_is_asked"
myip ip https://icanhazip.com
assert_contains "Public IP:  203.0.113.7" "$OUT" "until one answers"
assert_equals "https://api.ipify.org https://ifconfig.me https://icanhazip.com" "$CALLS" "in order"
myip ip no-service
assert_contains "Public IP:  unavailable" "$OUT" "none: unavailable"

test_start "the_local_address_without_ip"
myip ifconfig https://api.ipify.org
assert_contains "Local IP:   192.0.2.20" "$OUT" "ifconfig's first one that is not loopback"
myip hostname https://api.ipify.org
assert_contains "Local IP:   192.0.2.30" "$OUT" "else hostname's first one"

# A tool without an address ended the script, with no output at all.
test_start "offline"
export OFFLINE=1
for tool in ip ifconfig hostname; do
  myip "$tool" no-service
  assert_equals "0:Public IP:  unavailable
Local IP:   unavailable" "$RC:$OUT" "with $tool, says so"
done
myip ip no-service --json
assert_equals '{"public": "unavailable", "local": "unavailable"}' "$OUT" "also as JSON"

print_summary
