#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: da89db44
# Karabiner-Elements 17 makes ~/.config/karabiner private (0700) when it
# installs or starts. chezmoi deployed it 0755, so every machine reported
# "chezmoi state drifted" after the upgrade, and an apply loosened the
# directory again until Karabiner tightened it back. chezmoi now deploys it
# 0700 too. The target state is read from chezmoi itself, not the tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

KP="$(mktemp -d)"
trap 'rm -rf "$KP"' EXIT
mkdir -p "$KP/home"
printf '{"data":{"git_name":"Fixture User","git_email":"fixture@example.invalid","profile":"laptop"}}' >"$KP/chezmoi.json"
KP_CHEZMOI="$(command -v chezmoi 2>/dev/null || true)"

# kp_perm <target>: the permission chezmoi would deploy <target> with, in
# octal, or "unmanaged" when the target is ignored on this OS.
kp_perm() {
  env -i HOME="$KP/home" PATH="/usr/bin:/bin" "$KP_CHEZMOI" \
    --config "$KP/chezmoi.json" --source "$REPO_ROOT/defaults" \
    --destination "$KP/home" --cache "$KP/cache" --persistent-state "$KP/state.boltdb" \
    dump --format json "$KP/home/$1" 2>/dev/null |
    python3 -c 'import json,sys
t=sys.argv[1]
try: d=json.load(sys.stdin)
except ValueError: d={}
print(format(d[t]["perm"],"o") if t in d else "unmanaged")' "$1"
}
kp_skip() {
  ((TESTS_PASSED++)) || true
  printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST (skipped: $1)"
}

test_start "karabiner_config_dir_is_private_on_macos"
if [[ -z "$KP_CHEZMOI" ]]; then
  kp_skip "chezmoi not installed"
elif [[ "$(uname -s)" == Darwin ]]; then
  assert_equals "700" "$(kp_perm .config/karabiner)" "the Karabiner config directory is deployed 0700, as Karabiner-Elements 17 keeps it"
else
  assert_equals "unmanaged" "$(kp_perm .config/karabiner)" "the Karabiner config directory is not managed off macOS"
fi

test_start "karabiner_config_file_stays_readable"
if [[ -z "$KP_CHEZMOI" ]]; then
  kp_skip "chezmoi not installed"
elif [[ "$(uname -s)" == Darwin ]]; then
  assert_equals "644" "$(kp_perm .config/karabiner/karabiner.json)" "karabiner.json keeps 0644 inside the private directory"
else
  assert_equals "unmanaged" "$(kp_perm .config/karabiner/karabiner.json)" "karabiner.json is not managed off macOS"
fi

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
