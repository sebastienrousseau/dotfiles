#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for P2.15 (egress isolation).
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../../.." && pwd)"
source "$REPO_ROOT/tests/framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/p2-gov.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
export TMPDIR="$WORK"

# 2. P2.15: Egress isolation harness
test_start "p2_15_egress_isolation_passes_local_and_blocks_curl"
out="$(bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --cmd "true" 2>&1)"
assert_equals 0 $? "local command with zero egress passes"
assert_contains "0 egress calls" "$out" "reports zero egress calls"

rc=0
bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --cmd "curl https://example.invalid" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "unexpected curl egress fails closed"

rc=0
bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --cmd "false" >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "failing local command returns 1"

rc=0
bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "missing --cmd exits 2"

rc=0
bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --bogus >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "unknown flag exits 2"

rc=0
bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --allow example.invalid --cmd true >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "--allow without --netns is refused: the stand-ins cannot tell hosts apart"

rc=0
out="$(bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --help 2>&1)" || rc=$?
assert_equals 0 "$rc" "--help exits 0"
assert_contains 'Usage: check-egress-isolation.sh [--netns [--allow HOST[:PORT]]...] --cmd "<command>"' "$out" "with the usage"

assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'egress-check.*')" "no run leaves its work folder"

# What --netns records is tested in test_ai_egress.sh, where it can run.
mkdir -p "$WORK/no-netns"
printf '#!/bin/sh\nexit 1\n' >"$WORK/no-netns/unshare"
chmod +x "${WORK:?}/no-netns/unshare"
rc=0
PATH="$WORK/no-netns:$PATH" bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --netns --cmd true >/dev/null 2>&1 || rc=$?
assert_equals 2 "$rc" "--netns where there are no namespaces is an error, not a pass"

# The commands that only read this machine. The kernel cuts the network off
# too where it allows that (Linux with user namespaces); elsewhere the
# stand-ins for curl, wget, nc, ssh and scp report an attempt. dot ai's
# commands, some of which run the agents installed here, are in
# test_ai_egress.sh.
test_start "p2_15_local_commands_stay_offline"
NETNS=()
! bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" --netns --cmd true >/dev/null 2>&1 || NETNS=(--netns)
mkdir -p "$WORK/offline-home"
for c in version help "ai status" "secret list" "cli hook status" "agent mode"; do
  rc=0
  out="$(HOME="$WORK/offline-home" bash "$REPO_ROOT/tools/ci/check-egress-isolation.sh" ${NETNS[@]+"${NETNS[@]}"} \
    --cmd "bash '$REPO_ROOT/bin/dot' $c" 2>&1)" || rc=$?
  assert_equals "0" "$rc" "dot $c: ${out##*$'\n'}"
done

# 3. Recommendations, heal_missing_critical_files & uuid clipboard behavioural guards
test_start "p1_35_refactored_helpers_behavioural_guards"
mkdir -p "$WORK/empty-home" "$WORK/min-bin"
for t in bash tr printf echo git awk sed grep cut wc head tail cat mkdir rm dirname basename; do
  p="$(command -v "$t" 2>/dev/null || true)"
  [[ -n "$p" ]] && ln -sf "$p" "$WORK/min-bin/$t"
done
rec_out="$(HOME="$WORK/empty-home" PATH="$WORK/min-bin" bash "$REPO_ROOT/plugins/security/libexec/security-score.sh" 2>&1 || true)"
assert_contains "Install age" "$rec_out" "recommends age when absent"
assert_contains "Install SOPS" "$rec_out" "recommends SOPS when absent"
assert_contains "Generate ED25519" "$rec_out" "recommends ED25519 key when absent"

# heal_missing_critical_files handles missing chezmoi, dry-run, and failing apply
rc=0
HOME="$WORK/empty-home" PATH="$WORK/min-bin" bash -c '
  ISSUES_FOUND=0; FIXES_APPLIED=0; DRY_RUN=0; CHEZMOI_APPLIED=0
  log_dry() { :; }; persist_log() { :; }; _pkg_install() { return 1; }
  source "'"$REPO_ROOT"'/plugins/doctor/libexec/heal-system.sh"
  heal_missing_critical_files
' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "heal_missing_critical_files returns 1 without chezmoi"

mkdir -p "$WORK/heal-bin"
ln -sf "$WORK/min-bin"/* "$WORK/heal-bin/"
printf '#!/usr/bin/env bash\nexit 0\n' >"$WORK/heal-bin/chezmoi"
chmod +x "$WORK/heal-bin/chezmoi"
HOME="$WORK/empty-home" PATH="$WORK/heal-bin" bash -c '
  ISSUES_FOUND=0; FIXES_APPLIED=0; DRY_RUN=1; CHEZMOI_APPLIED=0
  log_dry() { :; }; persist_log() { :; }; _pkg_install() { return 0; }
  source "'"$REPO_ROOT"'/plugins/doctor/libexec/heal-system.sh"
  heal_missing_critical_files
' >/dev/null 2>&1
assert_equals 0 $? "heal_missing_critical_files returns 0 in DRY_RUN=1"

rc=0
HOME="$WORK/empty-home" PATH="$WORK/heal-bin" bash -c '
  ISSUES_FOUND=0; FIXES_APPLIED=0; DRY_RUN=0; CHEZMOI_APPLIED=0
  log_dry() { :; }; persist_log() { :; }; _pkg_install() { return 1; }
  source "'"$REPO_ROOT"'/plugins/doctor/libexec/heal-system.sh"
  heal_missing_critical_files
' >/dev/null 2>&1 || rc=$?
assert_equals 1 "$rc" "heal_missing_critical_files returns 1 when apply fails"

# uuid_copy clipboard helper returns 0 when pbcopy succeeds
mkdir -p "$WORK/uuid-stub"
printf '#!/usr/bin/env bash\necho "11111111-2222-3333-4444-555555555555"\n' >"$WORK/uuid-stub/uuidgen"
printf '#!/usr/bin/env bash\ncat >/dev/null\n' >"$WORK/uuid-stub/pbcopy"
chmod +x "$WORK/uuid-stub/uuidgen" "$WORK/uuid-stub/pbcopy"
u_out="$(PATH="$WORK/uuid-stub:/usr/bin:/bin" bash -c 'set -e; source "'"$REPO_ROOT"'/defaults/.chezmoitemplates/aliases/uuid/uuid.aliases.sh"; uuid_copy')"
assert_equals "11111111-2222-3333-4444-555555555555" "$u_out" "uuid_copy prints lowercase UUID after pbcopy"

print_summary
