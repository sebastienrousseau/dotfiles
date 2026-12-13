#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for scripts/security/check-disclosure-key-expiry.sh (P1.43 / F43).
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SCRIPT="$REPO_ROOT/scripts/security/check-disclosure-key-expiry.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/key-expiry.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/nogpg"
for t in bash dirname sed date mktemp chmod rm grep awk cat; do
  p="$(command -v "$t" 2>/dev/null || true)"
  [[ -n "$p" ]] && ln -s "$p" "$WORK/nogpg/$t"
done

test_start "missing_gpg_fails_closed_in_ci"
CI=true PATH="$WORK/nogpg" bash "$SCRIPT" >/dev/null 2>&1
assert_equals 1 $? "missing gpg exits 1 under CI=true"

test_start "missing_gpg_warns_only_outside_ci"
CI=false PATH="$WORK/nogpg" bash "$SCRIPT" >/dev/null 2>&1
assert_equals 0 $? "missing gpg exits 0 locally"

test_start "no_expiry_key_fails_closed"
mkdir -p "$WORK/fakegpg"
cp -P "$WORK/nogpg/"* "$WORK/fakegpg/"
cat >"$WORK/fakegpg/gpg" <<'SH'
#!/usr/bin/env bash
if [[ "$*" == *"--import"* ]]; then
  echo "gpg: Total number processed: 1" >&2
  echo "gpg:               imported: 1" >&2
  exit 0
fi
echo "pub:u:4096:1:DEADBEEF:1700000000:0:::u:::scESC::::::23::0:"
SH
chmod +x "$WORK/fakegpg/gpg"
CI=true PATH="$WORK/fakegpg" bash "$SCRIPT" >/dev/null 2>&1
assert_equals 1 $? "key with expiry=0 fails closed"

test_start "key_expiring_in_45_days_fails_default_60_day_gate"
now="$(date -u +%s)"
exp45=$((now + 45 * 86400))
cat >"$WORK/fakegpg/gpg" <<SH
#!/usr/bin/env bash
if [[ "\$*" == *"--import"* ]]; then
  echo "gpg:               imported: 1" >&2
  exit 0
fi
echo "pub:u:4096:1:DEADBEEF:1700000000:${exp45}:::u:::scESC::::::23::0:"
SH
chmod +x "$WORK/fakegpg/gpg"
CI=true PATH="$WORK/fakegpg" bash "$SCRIPT" >/dev/null 2>&1
assert_equals 1 $? "key expiring in 45 days fails default 60-day threshold"

test_summary
