#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for plugins/doctor/libexec/diagnose/toolchain.sh.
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
command_path() { printf '%s/bin/%s' "$WORK" "$1"; }

source "$REPO_ROOT/plugins/doctor/libexec/diagnose/toolchain.sh"

test_start "doctor_toolchain_resource_guard_is_idempotent"
source "$REPO_ROOT/plugins/doctor/libexec/diagnose/toolchain.sh"
assert_equals 0 $? "re-sourcing returns 0"

test_start "tools_mise_did_not_install_are_a_finding"
# pins ANSWER STATUS: what the check says when mise answers so.
pins() {
  : >"$EVENTS"
  (
    _toolchain_installing() { return 1; }
    _toolchain_provisioned() { return 0; }
    eval "dot_mise_missing() { printf '%s' '$1'; return $2; }"
    FAKE_PRESENT=mise _doctor_mise_pins
  )
  cat "$EVENTS"
}
assert_equals "FAIL:mise tools:not installed: bat, fd. Install them: cd ~ && mise install" "$(pins "bat, fd" 0)" "they are named"
assert_equals "" "$(pins "" 0)" "none is no finding"
assert_equals "" "$(pins "bat" 1)" "and neither is a mise that gave no answer"

# From here on chezmoi names $SOURCE, which is there unless a test says so.
SOURCE="$WORK"
chezmoi() { [[ "$1" != source-path ]] || printf '%s\n' "$SOURCE"; }

test_start "an_account_without_a_source_gets_no_advice_to_run_install_sh"
: >"$EVENTS"
rm -rf "${XDG_STATE_HOME:?}"
SOURCE="$WORK/not-there" _DOT_NO_SOURCE=""
_missing "starship"
(
  _toolchain_installing() { return 1; }
  dot_mise_missing() { printf 'bat'; }
  FAKE_PRESENT=mise _doctor_mise_pins
)
SOURCE="$WORK" _DOT_NO_SOURCE=""
assert_equals $'OK:starship:not part of this system\nOK:mise tools:not part of this system: bat' "$(cat "$EVENTS")" "what is missing is named, as no fault"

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

# ── a setup that goes on in the background (install/lib/provision.sh) ───
STATE="$XDG_STATE_HOME/dot/provision"
# setup_says: what the doctor says of the setup and of a missing tool.
setup_says() {
  : >"$EVENTS"
  _TOOLCHAIN_INSTALLING=""
  _doctor_setup
  _missing "starship"
  cat "$EVENTS"
}

test_start "doctor_setup_says_nothing_of_a_machine_never_provisioned"
assert_equals "FAIL:starship:missing" "$(setup_says)" "only the missing tool"

test_start "doctor_setup_names_what_is_still_installing"
printf 'run_onchange_10-linux-packages.sh.tmpl\nrun_onchange_50-install-fonts.sh\nrun_once_install_zsh.sh.tmpl\n' >"$STATE/plan"
printf 'run_onchange_10-linux-packages.sh.tmpl 0\n' >"$STATE/status"
echo "$$ $(provision_born "$$")" >"$STATE/run"
out="$(setup_says)"
assert_contains "WARN:setup:still installing in the background: install-fonts, zsh (log: $STATE/log)" "$out" "the steps left"
assert_contains "WARN:starship:being installed in the background" "$out" "a missing tool is on its way, not a failure"

printf 'run_onchange_50-install-fonts.sh 4\n' >>"$STATE/status"
assert_contains "in the background: zsh; failed so far: install-fonts (exit 4) (log:" "$(setup_says)" "a step that failed is named before the rest ends"
printf 'run_onchange_10-linux-packages.sh.tmpl 0\n' >"$STATE/status"

# files_say STATUS: what the doctor says when chezmoi verify ends with STATUS.
files_say() (
  : >"$EVENTS"
  _TOOLCHAIN_INSTALLING=""
  chezmoi() { [[ "$*" == "verify --exclude=always" ]] && return "$status"; }
  status="$1"
  _doctor_chezmoi_state
  cat "$EVENTS"
)
test_start "files_that_wait_for_a_tool_are_no_fault_yet"
assert_equals "WARN:chezmoi state:differs while tools are being installed in the background; once that has ended, run: dot sync" \
  "$(files_say 1)" "while the setup runs"
assert_equals "OK:chezmoi state:synchronized" "$(files_say 0)" "and files that are right are well"

test_start "doctor_setup_fails_when_it_was_cut_short"
echo "$$ long ago" >"$STATE/run"
assert_equals "FAIL:chezmoi state:drifted (run dot doctor drift show)" "$(files_say 1)" "files that differ are a fault again"
out="$(setup_says)"
assert_contains "FAIL:setup:stopped before it installed: install-fonts, zsh" "$out" "a reboot in the middle"
assert_contains "FAIL:starship:missing" "$out" "a missing tool is missing again"

test_start "doctor_setup_names_what_failed"
printf 'run_onchange_50-install-fonts.sh 4\nrun_once_install_zsh.sh.tmpl skipped\n' >>"$STATE/status"
echo 1 >"$STATE/result"
mkdir -p "$WORK/tree/defaults" && echo defaults >"$WORK/tree/.chezmoiroot"
chezmoi() { printf '%s\n' "$WORK/tree/defaults"; }
assert_contains "FAIL:setup:not installed: install-fonts (exit 4) (log: $STATE/log); retry with: bash $(cd "$WORK/tree" && pwd -P)/install.sh --provision" \
  "$(setup_says)" "with how to retry, in the dotfiles that are applied"
unset -f chezmoi

test_start "doctor_setup_is_well_when_all_is_installed"
printf 'run_onchange_10-linux-packages.sh.tmpl 0\n' >"$STATE/status"
echo 0 >"$STATE/result"
assert_contains "OK:setup:everything was installed" "$(setup_says)" "nothing is left"

test_start "doctor_core_shells_all_branches"
: >"$EVENTS"
FAKE_PRESENT="zsh starship nu"
_doctor_core_shells
out="$(cat "$EVENTS")"
assert_contains "OK:zsh:" "$out" "reports present zsh"
assert_contains "OK:fish:optional (not installed)" "$out" "fish is optional"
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
assert_contains "OK:nu:optional (not installed)" "$(cat "$EVENTS")" "a missing nu is no fault"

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

# Case 2: pueue not running: said, and not started, since doctor only reads
: >"$EVENTS"
cat >"$WORK/bin/pueued" <<EOF
#!/usr/bin/env bash
touch "$WORK/pueue-up"
exit 0
EOF
chmod +x "$WORK/bin/pueued"
rm -f "$WORK/pueue-up"
PATH="$WORK/bin:$PATH" FAKE_PUEUE_RUNNING="$WORK/pueue-up" _doctor_infrastructure
assert_contains "OK:pueue daemon:not running; silent-run starts it" "$(cat "$EVENTS")" "says that the daemon is stopped"
assert_false "[[ -e '$WORK/pueue-up' ]]" "and does not start it"

# Case 3: pueue not running and no pueued available
: >"$EVENTS"
rm -f "$WORK/bin/pueued" "$WORK/pueue-up"
PATH="$WORK/empty" FAKE_PUEUE_RUNNING="$WORK/pueue-up" _doctor_infrastructure
assert_contains "OK:pueue daemon:not running; silent-run starts it" "$(cat "$EVENTS")" "nor is it a fault without pueued"

test_summary
