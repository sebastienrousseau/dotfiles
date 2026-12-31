#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# Branch coverage for plugins/security/libexec/encryption-check.sh. The
# platform is pinned through _DOT_PLATFORM_ID (honoured by
# lib/dot/platform.sh) and the probes (`fdesetup`, `findmnt`, `lsblk`)
# are PATH shims, so every arm of the case statement runs on any
# host without reading real disk-encryption state.
#
# AUTO-GENERATED: false (hand-written)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

# Route child xtrace to the runner's trace stream even when a probe
# captures 2>&1 (fd 19: fd 9 is taken by lock handling elsewhere).
exec 21>&2
export BASH_XTRACEFD=21

SCRIPT_FILE="$REPO_ROOT/plugins/security/libexec/encryption-check.sh"
BASH_BIN="$(command -v bash)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# A PATH that carries only the tools ui.sh/platform.sh need, plus
# whatever shim a case adds. Lets a test remove `fdesetup` or `lsblk` from
# view on hosts that ship them.
_link_real_tools() {
  local dir="$1" t p
  shift
  for t in "$@"; do
    p="$(command -v "$t" 2>/dev/null || true)"
    [[ -n "$p" ]] && ln -sf "$p" "$dir/$t"
  done
}
_base="$DOTFILES_COV_TMPDIR/base"
mkdir -p "$_base"
_link_real_tools "$_base" bash dirname uname tput cat grep sed awk head tr mkdir date

_mk_shim() { # <dir> <name> <body>
  mkdir -p "$1"
  printf '#!/usr/bin/env bash\n%s\n' "$3" >"$1/$2"
  chmod +x "$1/$2"
}

_run() { # <platform> <path> [args]
  local platform="$1" path="$2"
  shift 2
  _DOT_PLATFORM_ID="$platform" PATH="$path" "$BASH_BIN" "$SCRIPT_FILE" "$@" 2>&1
}

# _case <dir>: a fresh shim folder.
_case() { _d="$DOTFILES_COV_TMPDIR/$1" && mkdir -p "$_d"; }

# _verdict <platform> <rc> <text> <message>: the shims in _d decide.
_verdict() {
  local out rc=0
  out="$(_run "$1" "$_d:$_base")" || rc=$?
  assert_equals "$2" "$rc" "$4: exit code"
  assert_contains "$3" "$out" "$4: verdict"
}

test_start "macos_filevault"
_case fv
_mk_shim "$_d" fdesetup 'echo "FileVault is On."'
_verdict macos 0 "FileVault is on" "on"
_mk_shim "$_d" fdesetup 'echo "FileVault is Off."'
_verdict macos 1 "FileVault is off" "off"
_mk_shim "$_d" fdesetup 'exit 1'
_verdict macos 2 "cannot tell" "no answer"
_case fv-none
_verdict macos 2 "cannot tell" "no fdesetup"

test_start "linux_reads_the_disk_below_the_system_and_home"
_case luks
_mk_shim "$_d" findmnt 'echo /dev/mapper/root'
_mk_shim "$_d" lsblk 'printf "crypt\npart\ndisk\n"'
_verdict linux 0 "on an encrypted disk" "LUKS under both"
_verdict wsl 0 "on an encrypted disk" "and on WSL"
_mk_shim "$_d" lsblk 'printf "part\ndisk\n"'
_verdict linux 1 "your home is not on an encrypted disk" "no crypt layer"
_verdict wsl 2 "BitLocker" "on WSL, Windows decides"

test_start "a_luks_stick_does_not_encrypt_the_system"
_case mixed
_mk_shim "$_d" findmnt '[ "${@: -1}" = / ] && echo /dev/sda2 || echo /dev/mapper/home'
_mk_shim "$_d" lsblk 'case "${@: -1}" in /dev/mapper/*) printf "crypt\ndisk\n" ;; *) printf "part\ndisk\n" ;; esac'
_verdict linux 1 "your home is encrypted, the system is not" "only one of the two"

test_start "linux_that_cannot_be_read_exits_2"
_case nothing
_verdict linux 2 "cannot tell" "neither findmnt nor lsblk"
_mk_shim "$_d" findmnt 'echo zroot/ROOT/default'
_mk_shim "$_d" lsblk 'exit 1'
_verdict linux 2 "cannot tell" "a file system on no block device"

test_start "unsupported_platform_exits_1"
_case bsd
_verdict bsd 1 "Unsupported OS" "bsd"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
