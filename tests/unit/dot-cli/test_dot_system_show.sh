#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2034 # SANDBOX_ENV is cli_sandbox.sh's
# `dot system show` (plugins/system/libexec/system/host.sh) and `dot system
# settings show` (plugins/system/libexec/tuning/show.sh), on fixtures of /proc, /sys and
# /etc and stubs of the macOS tools.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/cli_sandbox.sh"
field() { jq -r "$1" <<<"$OUT"; }

PROC="$WORK/proc"
platform() { SANDBOX_ENV=(_DOT_PLATFORM_ID="$1" DOT_PROC="$PROC" DOT_SYSFS="$WORK/sys" DOT_ETC="$WORK/etc" "${@:2}"); }

test_start "a_machine_that_says_nothing"
for id in linux macos bsd; do
  platform "$id"
  sandbox_dot system show --json
  assert_equals "0" "$RC" "$id: exit 0"
  assert_equals "valid" "$(sandbox_valid system-host.v1.schema.json)" "$id: valid"
  assert_equals "null null null null" "$(field '"\(.os) \(.cpu) \(.cores) \(.memory_bytes)"')" "$id: null, not a guess"
done
sandbox_dot system show
assert_contains "unknown" "$OUT" "and unknown as text"

test_start "linux"
mkdir -p "$PROC" "$WORK/etc" "$WORK/sys/devices/virtual/dmi/id"
printf 'processor : 0\nmodel name\t: Fast CPU | 9000\nprocessor : 1\n' >"$PROC/cpuinfo"
echo "MemTotal:       1048576 kB" >"$PROC/meminfo"
echo "90061.5 1.0" >"$PROC/uptime"
echo 'PRETTY_NAME="Test Linux 1"' >"$WORK/etc/os-release"
echo "Model T" >"$WORK/sys/devices/virtual/dmi/id/product_name"
platform linux
sandbox_dot system show --json
assert_equals "valid" "$(sandbox_valid system-host.v1.schema.json)" "valid"
assert_equals "Test Linux 1/Model T/Fast CPU | 9000/2/1073741824/90061" \
  "$(field '[.os, .model, .cpu, .cores, .memory_bytes, .uptime_seconds] | map(tostring) | join("/")')" "each from its file"
sandbox_dot system show
assert_contains "1 days 1 hours" "$OUT" "uptime as text"

test_start "macos"
platform macos
sandbox_stub sw_vers <<'EOF'
echo 26.1
EOF
sandbox_stub sysctl <<'EOF'
case "$2" in
  hw.model) echo Mac16,1 ;;
  machdep.cpu.brand_string) echo "Apple M4" ;;
  hw.ncpu) echo 10 ;;
  hw.memsize) echo 17179869184 ;;
  kern.boottime) echo "{ sec = $(($(date +%s) - 7200)), usec = 5 } Mon" ;;
esac
EOF
sandbox_dot system show --json
assert_equals "valid" "$(sandbox_valid system-host.v1.schema.json)" "valid"
assert_equals "macOS 26.1/Mac16,1/Apple M4/10/17179869184/true" \
  "$(field '[.os, .model, .cpu, .cores, .memory_bytes, (.uptime_seconds >= 7200 and .uptime_seconds < 7300)] | map(tostring) | join("/")')" "each from its tool"

test_start "a_number_that_is_none"
sandbox_stub sysctl <<'EOF'
[ "$2" != hw.ncpu ] || echo "about 10"
EOF
sandbox_dot system show --json
assert_equals "null" "$(field .cores)" "null, whatever it ends in"

setting() { field ".settings[] | select(.name == \"$1\") | \"\(.now) \(.wanted) \(.status)\""; }
test_start "settings_linux"
platform linux
mkdir -p "$PROC/sys/vm" "$PROC/sys/net/ipv4"
echo 10 >"$PROC/sys/vm/swappiness"
echo 99 >"$PROC/sys/vm/dirty_ratio"
printf '4096\t87380\t16777216\n' >"$PROC/sys/net/ipv4/tcp_rmem"
sandbox_dot system settings show --json
assert_equals "0" "$RC" "exit 0"
assert_equals "valid" "$(sandbox_valid system-settings.v1.schema.json)" "valid"
assert_equals "linux laptop" "$(field '"\(.platform) \(.profile)"')" "for this system and profile"
assert_equals "10 10 applied|99 15 differs|4096 87380 16777216 4096 87380 16777216 applied|null 2097152 unknown" \
  "$(setting vm.swappiness)|$(setting vm.dirty_ratio)|$(setting net.ipv4.tcp_rmem)|$(setting fs.file-max)" "applied, differs and unknown"
sandbox_dot system settings show
assert_contains "laptop profile" "$OUT" "as text, for the profile"
assert_contains "99; apply sets 15" "$OUT" "what differs, and what apply would set"
assert_contains "unknown; apply sets 2097152" "$OUT" "what could not be read"
sandbox_dot system settings show extra
assert_equals "64" "$RC" "an argument it does not take"
platform bsd
sandbox_dot system settings show
assert_equals "1" "$RC" "a system dot sets nothing on"
platform linux DOTFILES_PROFILE=server
sandbox_dot system settings show --json
assert_equals "10 1 differs" "$(setting vm.swappiness)" "the server profile wants another value"
platform linux DOTFILES_PROFILE=bogus
sandbox_dot system settings show
assert_equals "64" "$RC" "a profile there is not"

# What apply sets is what show wants: each sysctl call against each row.
test_start "show_and_apply_agree"
sandbox_stub sudo <<'EOF'
[ "$1" != tee ] || cat >/dev/null
[ "$1" != sysctl ] || echo "$3" >>"$WORK/applied"
EOF
platform linux DOTFILES_PROFILE=desktop DOTFILES_TUNING=1
sandbox_dot system settings show --json
wanted="$(field '.settings[] | "\(.name)=\(.wanted)"')"
sandbox_dot system settings apply
assert_equals "$wanted" "$(cat "$WORK/applied")" "the same settings in the same order"

test_start "settings_macos"
platform macos
sandbox_dot system settings show --json
assert_equals "unknown" "$(field '[.settings[].status] | unique | join(" ")')" "no defaults: unknown"
sandbox_stub defaults <<'EOF'
case "$2 $3" in
  "-g KeyRepeat") echo 2 ;;
  "com.apple.finder ShowPathbar") echo 1 ;;
  "com.apple.finder ShowStatusBar") echo 0 ;;
  *) echo "does not exist" >&2 && exit 1 ;;
esac
EOF
sandbox_dot system settings show --json
assert_equals "valid" "$(sandbox_valid system-settings.v1.schema.json)" "valid"
assert_equals "2 2 applied|true true applied|false true differs|default 0 differs" \
  "$(setting 'NSGlobalDomain KeyRepeat')|$(setting 'com.apple.finder ShowPathbar')|$(setting 'com.apple.finder ShowStatusBar')|$(setting 'com.apple.dock autohide-delay')" \
  "booleans as they are written, and macOS's own default"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
