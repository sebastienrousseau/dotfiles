#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Unit tests for dot/lib/bento.sh

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

BENTO_FILE="$REPO_ROOT/lib/dot/bento.sh"

# Test: bento.sh file exists
test_start "bento_file_exists"
assert_file_exists "$BENTO_FILE" "bento.sh should exist"

# Test: execution output
test_start "bento_execution"
output=$(bash "$BENTO_FILE" 2>/dev/null)
if [[ $output == *"D O T F I L E S"* ]]; then
  ((TESTS_PASSED++)) || true
  printf "  ${GREEN}✓${NC} $CURRENT_TEST: renders output correctly\n"
else
  ((TESTS_FAILED++)) || true
  printf "  ${RED}✗${NC} $CURRENT_TEST: output missing branding\n"
fi

# The system's name on the card, with stand-ins for uname and for the grep that
# looks into /proc.
test_start "bento_names_the_system"
STUBS="$(mktemp -d "${TMPDIR:-/tmp}/bento.XXXXXX")"
trap 'rm -rf "${STUBS:?}"' EXIT
while read -r kernel wsl name; do
  printf '#!/bin/sh\necho %s\n' "$kernel" >"$STUBS/uname"
  printf '#!/bin/sh\ncase "$*" in *osrelease*) exit %s ;; esac\nexec %s "$@"\n' "$wsl" "$(type -P grep)" >"$STUBS/grep"
  chmod +x "${STUBS:?}/uname" "${STUBS:?}/grep"
  assert_contains "$name" "$(PATH="$STUBS:$PATH" NO_COLOR=1 bash "$BENTO_FILE" 2>/dev/null)" "$kernel is shown as $name"
done <<'EOF'
Darwin 1 macOS
Linux 0 WSL
Linux 1 Linux
EOF

print_summary
