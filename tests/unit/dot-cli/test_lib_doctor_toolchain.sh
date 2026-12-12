#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for lib/dot/doctor-toolchain.sh.
# Achieves full branch coverage of _toolchain_provisioned, _missing,
# _doctor_core_shells, _doctor_modern_cli_tools, and _doctor_infrastructure.
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/doctor-toolchain.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export XDG_STATE_HOME="$WORK/state"
EVENTS="$WORK/events.log"

# Stubs for doctor.sh helpers
_section() { printf 'SECTION:%s\n' "$1" >>"$EVENTS"; }
_ok() { printf 'OK:%s:%s\n' "$1" "$2" >>"$EVENTS"; }
_warn() { printf 'WARN:%s:%s\n' "$1" "$2" >>"$EVENTS"; }
_fail() { printf 'FAIL:%s:%s\n' "$1" "$2" >>"$EVENTS"; }
pretty_path() { printf '%s' "$1"; }
tool_source() { printf 'mock'; }

FAKE_PRESENT=""
check_cmd() {
  case " $FAKE_PRESENT " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}
get_cmd_path() { printf '%s/bin/%s' "$WORK" "$1"; }

source "$REPO_ROOT/lib/dot/doctor-toolchain.sh"

test_start "doctor_toolchain_resource_guard_is_idempotent"
source "$REPO_ROOT/lib/dot/doctor-toolchain.sh"
assert_equals 0 $? "re-sourcing returns 0"

test_start "doctor_toolchain_missing_warns_before_provision_and_fails_after"
: >"$EVENTS"
rm -rf "$XDG_STATE_HOME"
_missing "starship"
assert_contains "WARN:starship:not installed (toolchain not provisioned: install.sh --provision)" "$(cat "$EVENTS")" "warns before provisioning"

: >"$EVENTS"
mkdir -p "$XDG_STATE_HOME/dot/provision"
printf 'abc123\n' >"$XDG_STATE_HOME/dot/provision/hashes"
_missing "starship"
assert_contains "FAIL:starship:missing" "$(cat "$EVENTS")" "fails after provisioning"

test_start "doctor_core_shells_all_branches"
: >"$EVENTS"
FAKE_PRESENT="zsh starship nu"
_doctor_core_shells
out="$(cat "$EVENTS")"
assert_contains "OK:zsh:" "$out" "reports present zsh"
assert_contains "WARN:fish:optional" "$out" "fish is optional"
assert_contains "OK:starship:" "$out" "reports present starship"
assert_contains "OK:nu:" "$out" "reports present nu"

: >"$EVENTS"
FAKE_PRESENT="nushell"
_doctor_core_shells
out="$(cat "$EVENTS")"
assert_contains "FAIL:zsh:missing" "$out" "missing zsh fails when provisioned"
assert_contains "OK:nu:" "$out" "nushell fallback reports nu"

: >"$EVENTS"
FAKE_PRESENT=""
_doctor_core_shells
assert_contains "WARN:nu:optional" "$(cat "$EVENTS")" "missing nu warns optional"

test_start "doctor_modern_cli_tools_all_branches"
: >"$EVENTS"
rm -rf "$XDG_STATE_HOME"
FAKE_PRESENT="rg batcat fzf"
_doctor_modern_cli_tools
out="$(cat "$EVENTS")"
assert_contains "OK:rg:" "$out" "reports rg"
assert_contains "(batcat)" "$out" "batcat satisfies bat"
assert_contains "FAIL:chezmoi:missing" "$out" "chezmoi always fails even unprovisioned"
assert_contains "WARN:zoxide:" "$out" "other missing tools warn unprovisioned"

test_start "doctor_infrastructure_all_branches_and_pueue_states"
mkdir -p "$WORK/bin"
cat >"$WORK/bin/pueue" <<'EOF'
#!/usr/bin/env bash
[[ -f "${FAKE_PUEUE_RUNNING:-/nonexistent}" ]]
EOF
chmod +x "$WORK/bin/pueue"

# Case 1: pueue already running, nix missing is optional ok
: >"$EVENTS"
FAKE_PRESENT="pueue age"
touch "$WORK/pueue-up"
FAKE_PUEUE_RUNNING="$WORK/pueue-up" _doctor_infrastructure
out="$(cat "$EVENTS")"
assert_contains "OK:nix:optional (not installed)" "$out" "nix is optional ok"
assert_contains "OK:pueue daemon:running" "$out" "reports running pueue"

# Case 2: pueue not running, pueued starts it
: >"$EVENTS"
cat >"$WORK/bin/pueued" <<EOF
#!/usr/bin/env bash
touch "$WORK/pueue-up"
exit 0
EOF
chmod +x "$WORK/bin/pueued"
rm -f "$WORK/pueue-up"
PATH="$WORK/bin:$PATH" FAKE_PUEUE_RUNNING="$WORK/pueue-up" _doctor_infrastructure
assert_contains "OK:pueue daemon:started" "$(cat "$EVENTS")" "starts pueue daemon when stopped"

# Case 3: pueue not running and no pueued available
: >"$EVENTS"
rm -f "$WORK/bin/pueued" "$WORK/pueue-up"
PATH="$WORK/empty" FAKE_PUEUE_RUNNING="$WORK/pueue-up" _doctor_infrastructure
assert_contains "WARN:pueue daemon:not running (pueued -d)" "$(cat "$EVENTS")" "warns when pueue stopped and pueued missing"

test_summary
