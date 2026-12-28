#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# proofs/Dotfiles/Cost.lean counts how often `dot WORD...` searches the command
# table, and proves that 40 times is enough for any table. Here the passes of
# the real lookup are counted in its trace, and `dot --version` is run where
# no process can be started.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"
source "$REPO_ROOT/tests/framework/config_query.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-cost.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
source "$REPO_ROOT/lib/dot/names.sh"
_DOT_SRC="$REPO_ROOT" VERSION=0.0.0
_dot_table_load

# A search of the table is `[[ $table == ... ]]` or `=~`. The table starts with
# a line break, so in the trace that is a line with nothing after the [[.
PS4=+
cost_row() {
  local passes
  # shellcheck disable=SC2086 # the row's words
  passes="$( (
    set -x
    _dot_resolve $1
  ) 2>&1 | LC_ALL=C grep -acx '+*\[\[ ')"
  printf '%s\t%s\n' "$1" "$passes"
}
test_start "a_command_is_found_in_as_many_passes_as_the_model_counts"
proof_replay cost-resolve cost_row
assert_equals "yes" "$(awk -F'\t' '$2 > most { most = $2 } END { print (most > 0 && most <= 40 ? "yes" : most) }' \
  "$PROOF_VECTORS/cost-resolve.tsv")" "and none takes more than the bound"

test_start "dot_version_starts_no_process"
# no_forks COMMAND...: run it where a fork fails. Root has no such limit.
no_forks() { (ulimit -u 1 2>/dev/null && exec "$@") 2>&1; }
if [[ "$(no_forks python3 -c 'import os; os.fork() and print("forked")')" == *forked ]]; then
  echo "  - SKIP this user can always start a process"
else
  assert_equals "dot $(config_query "$REPO_ROOT/defaults/.chezmoidata.toml" 'd["dotfiles_version"]')" \
    "$(no_forks "$BASH" "$REPO_ROOT/bin/dot" --version)" "it answers without one"
fi

print_summary
