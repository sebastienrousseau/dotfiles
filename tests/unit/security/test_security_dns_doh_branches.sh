#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# Branch coverage for plugins/security/libexec/dns-doh.sh. The platform is
# pinned through _DOT_PLATFORM_ID and `systemctl` / `sudo` are PATH
# shims, so the systemd-resolved arm runs (dry-run and apply) without
# changing any resolver on the host.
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

SCRIPT_FILE="$REPO_ROOT/plugins/security/libexec/dns-doh.sh"
BASH_BIN="$(command -v bash)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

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
_link_real_tools "$_base" bash dirname uname tput cat grep sed awk head tail tr mkdir date
# What programs ask: systemd-resolved, over TLS or not.
export DOT_ETC="$DOTFILES_COV_TMPDIR/settings"
mkdir -p "$DOT_ETC"
echo 'nameserver 127.0.0.53' >"$DOT_ETC/resolv.conf"

# sudo records what it is asked to run, and what goes to tee. systemctl says
# whether resolved is active, and fails to restart it when told so.
_sysd="$DOTFILES_COV_TMPDIR/sysd"
mkdir -p "$_sysd"
cat >"$_sysd/systemctl" <<'SHIM'
#!/usr/bin/env bash
[[ "$1" != is-active ]] || exit "${DNS_INACTIVE:-0}"
exit "${DNS_BROKEN:-0}"
SHIM
cat >"$_sysd/sudo" <<'SHIM'
#!/usr/bin/env bash
printf 'sudo %s\n' "$*" >>"${DNS_LOG:?}"
case "$1" in
  tee) cat >>"$DNS_LOG" ;;
  systemctl) exec "$@" ;;
esac
SHIM
cat >"$_sysd/resolvectl" <<'SHIM'
#!/usr/bin/env bash
printf 'Global\n  Protocols: %sDNSOverTLS\n  resolv.conf mode: stub\n  DNS Servers: 1.1.1.1\n' "${DNS_TLS:-+}"
SHIM
chmod +x "${_sysd:?}/systemctl" "${_sysd:?}/sudo" "${_sysd:?}/resolvectl"
export DNS_LOG="$DOTFILES_COV_TMPDIR/dns.log"
CONF=/etc/systemd/resolved.conf.d/99-dotfiles-dns.conf

_run() { # <platform> <path> [args]
  local platform="$1" path="$2"
  shift 2
  _DOT_PLATFORM_ID="$platform" PATH="$path" "$BASH_BIN" "$SCRIPT_FILE" "$@" 2>&1
}

test_start "disabled_by_default_exits_1"
_out="$(DOTFILES_DOH='' _run linux "$_sysd:$_base")"
_rc=$?
assert_equals 1 "$_rc" "opt-in gate exits 1"
assert_contains "disabled by default" "$_out" "opt-in hint printed"
assert_contains "DOTFILES_DOH=1" "$_out" "re-run hint printed"

test_start "dry_run_linux_prints_planned_commands"
: >"$DNS_LOG"
_out="$(_run linux "$_sysd:$_base" --dry-run)"
_rc=$?
assert_equals 0 "$_rc" "dry-run exits 0"
assert_contains "dry-run (no changes will be made)" "$_out" "dry-run mode announced"
assert_contains "$CONF" "$_out" "the file it would write"
assert_contains "DNSOverTLS=yes" "$_out" "and what is in it"
assert_equals "" "$(cat "$DNS_LOG")" "dry-run never invokes sudo"

test_start "apply_linux_sets_resolved_for_good"
_out="$(DOTFILES_DOH=1 _run linux "$_sysd:$_base")"
_rc=$?
assert_equals 0 "$_rc" "apply exits 0"
assert_equals "sudo mkdir -p ${CONF%/*}
sudo tee $CONF
# dot security dns apply
[Resolve]
DNS=1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com
DNSOverTLS=yes
Domains=~.
sudo systemctl restart systemd-resolved" "$(cat "$DNS_LOG")" "a file resolved reads at each start, then a restart"
assert_contains "sudo rm $CONF" "$_out" "and the way back is named"

test_start "a_setting_that_does_not_hold_is_said"
_out="$(DNS_TLS=- DOTFILES_DOH=1 _run linux "$_sysd:$_base")"
assert_equals 1 $? "still in plain DNS exits 1"
assert_contains "asks in plain DNS" "$_out" "and says so"

test_start "a_resolved_that_does_not_start_is_put_back"
: >"$DNS_LOG"
_out="$(DNS_BROKEN=1 DOTFILES_DOH=1 _run linux "$_sysd:$_base")"
_rc=$?
assert_equals 1 "$_rc" "exits 1"
assert_equals "sudo rm -f $CONF
sudo systemctl restart systemd-resolved" "$(tail -n 2 "$DNS_LOG")" "the file goes and resolved starts without it"

test_start "without_a_running_resolved_nothing_changes"
: >"$DNS_LOG"
_out="$(DNS_INACTIVE=3 DOTFILES_DOH=1 _run wsl "$_sysd:$_base")"
_rc=$?
assert_equals 1 "$_rc" "exits 1"
assert_contains "not running" "$_out" "says why"
assert_equals "" "$(cat "$DNS_LOG")" "and never invokes sudo"

test_start "macos_points_at_browser_exits_0"
_out="$(DOTFILES_DOH=1 _run macos "$_base")"
_rc=$?
assert_equals 0 "$_rc" "macos exits 0"
assert_contains "DNS over HTTPS in your browser" "$_out" "browser hint printed"

test_start "unsupported_platform_exits_1"
_out="$(DOTFILES_DOH=1 _run bsd "$_base")"
_rc=$?
assert_equals 1 "$_rc" "unsupported platform exits 1"
assert_contains "Unsupported OS" "$_out" "unsupported platform reported"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
