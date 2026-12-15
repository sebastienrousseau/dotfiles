#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural unit tests for install/provision/run_onchange_30-darwin-mas.sh.
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

MAS_SCRIPT="$REPO_ROOT/install/provision/run_onchange_30-darwin-mas.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/darwin-mas.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$WORK/bin" "$WORK/home/.config/mas"
cat >"$WORK/bin/uname" <<'SH'
#!/usr/bin/env bash
echo "Darwin"
SH
cat >"$WORK/bin/mas" <<'SH'
#!/usr/bin/env bash
case "${1:-}" in
  account) exit 0 ;;
  install) printf '%s\n' "${2:-}" >>"${MAS_LOG:?}"; exit 0 ;;
  *) exit 1 ;;
esac
SH
chmod +x "$WORK/bin/uname" "$WORK/bin/mas"

test_start "installs_numeric_ids_and_rejects_non_numeric_prefixes_or_suffixes"
cat >"$WORK/home/.config/mas/masapps.txt" <<'TXT'
# Mac App Store apps
Xcode 497799835
MalformedPrefix abc123
MalformedSuffix 123abc
TestFlight 899247664
TXT

: >"$WORK/installed.log"
out="$(
  HOME="$WORK/home" \
    PATH="$WORK/bin:$PATH" \
    MAS_LOG="$WORK/installed.log" \
    bash "$MAS_SCRIPT" 2>&1
)"
rc=$?
assert_equals 0 "$rc" "darwin mas provisioner exits 0"
assert_equals "$(printf '497799835\n899247664')" "$(cat "$WORK/installed.log")" "installs only strictly numeric IDs"
assert_contains "Skipping invalid MAS entry: MalformedPrefix abc123" "$out" "skips entry with non-digit prefix"
assert_contains "Skipping invalid MAS entry: MalformedSuffix 123abc" "$out" "skips entry with non-digit suffix"

print_summary
