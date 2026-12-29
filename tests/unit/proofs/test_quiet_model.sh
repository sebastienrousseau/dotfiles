#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# proofs/Dotfiles/Quiet.lean: `dot ui run` gives back the command's own status
# and shows what it printed when it fails. Here the real command runs a
# program that prints and ends as each row says.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

# Prints between two marks, so that every blank counts.
sandbox_stub speaker <<'EOF'
printf '<'; printf '%s' "$2"; printf '>'
exit "$1"
EOF

row() {
  local shown=""
  sandbox_dot ui run --label working speaker "$1" "$2"
  case "$ERR" in *"<"*">"*) shown="${ERR#*<}" && shown="${shown%>*}" ;; esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$RC" "$shown"
}
test_start "a_command_behind_one_line_goes_as_in_the_model"
proof_replay quiet row
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'dot-ui-run.*')" "its log is gone afterwards"

print_summary
