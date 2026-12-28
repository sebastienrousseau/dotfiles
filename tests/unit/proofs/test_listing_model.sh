#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# proofs/Dotfiles/Listing.lean says which commands `dot help all` prints and
# which words the completion offers. Here the real help and the generated
# bash completion answer.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-listing.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" ZDOTDIR="$WORK/home" XDG_CACHE_HOME="$WORK/cache" XDG_STATE_HOME="$WORK/state"
export XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data" NO_COLOR=1
mkdir -p "$HOME"

# offered PATH: the words completion offers after `dot PATH `.
offered() {
  local -a COMP_WORDS COMPREPLY=()
  local COMP_CWORD
  # shellcheck disable=SC2206 # a path is words
  COMP_WORDS=(dot $1 "")
  COMP_CWORD=$((${#COMP_WORDS[@]} - 1))
  _dot
  printf '%s' "${COMPREPLY[*]-}"
}

test_start "help_and_completion_list_what_the_model_says"
python3 "$REPO_ROOT/tools/docs/gen_completions.py" --shell bash --stdout >"$WORK/dot.bash"
# shellcheck source=/dev/null
source "$WORK/dot.bash"
bash "$REPO_ROOT/bin/dot" help all >"$WORK/help" 2>&1
{
  # Two blanks, `dot`, then the spelling in a column of 28.
  sed -n 's/^  dot \(.\{28\}\).*/\1/p' "$WORK/help" | sed 's/ *$//; s/^/help'$'\t''/'
  sed -n 's/^  \([0-9]*\) planned, not built yet.*/planned'$'\t''\1/p' "$WORK/help"
  while IFS= read -r line; do
    [[ "$line" == offer$'\t'* ]] || continue
    proof_columns "$line"
    printf 'offer\t%s\t%s\n' "${cols[1]}" "$(offered "${cols[1]}")"
  done <"$PROOF_VECTORS/listing.tsv"
} >"$WORK/actual"
proof_differences listing "$WORK/actual"

print_summary
