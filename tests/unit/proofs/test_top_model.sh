#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# proofs/Dotfiles/Top.lean: `dot top record` and `dot top report` reach the
# program dot-top only when it knows them. The real command answers every row.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/cli_sandbox.sh"

# top_row PROGRAM WORD: what `dot top WORD` does, with that program installed.
top_row() {
  local said=other word typed
  sandbox_unstub dot-top
  if [[ "$1" != none ]]; then
    {
      echo '[ "$1" != --help ] || { echo "Commands:"'
      for word in ${1#knows }; do [[ "$word" == nothing ]] || echo "echo \"  $word  does it\""; done
      echo 'exit 0; }'
      echo 'echo "program ran: $*"'
    } | sandbox_stub dot-top
  fi
  case "$2" in
    record) typed="record start" ;;
    report) typed="report show" ;;
    *) typed="$2" ;;
  esac
  # shellcheck disable=SC2086 # words, and none at all when it is empty
  sandbox_dot top $typed </dev/null
  case "$RC:$OUT$ERR" in
    "0:program ran: $typed") said=program ;;
    1:*"needs the program dot-top"*) said=install ;;
    127:*) said=unknown ;;
    0:*) said=card ;;
  esac
  printf '%s\t%s\t%s\n' "$1" "$2" "$said"
}
test_start "dot_top_runs_the_program_as_in_the_model"
proof_replay top top_row

print_summary
