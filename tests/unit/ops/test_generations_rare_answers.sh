#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# What a save before an apply says when chezmoi does not answer, and which
# source it writes down.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# record STATUS: a save when the question to chezmoi ends with STATUS.
record() {
  with_lib lib/dot/generations.sh '_dot_gen_status() { return '"$1"'; }; rc=0; dot_gen_record_apply pre_apply || rc=$?; echo "$rc"; ls -A'
}
test_start "a_save_without_an_answer_says_that_nothing_was_saved"
record 1
assert_contains "chezmoi cannot tell what the apply changes, so nothing was saved" "$OUT" "the reason"
assert_equals "0|1" "$RC|$(tail -n 1 <<<"$OUT")" "it fails, and leaves nothing behind"
record 2
assert_equals "0|2" "$RC|$OUT" "after a failed download, which was explained, it adds no words"

test_start "a_save_names_the_source_that_is_applied"
with_lib lib/dot/generations.sh 'dot_applied_tree() { echo "$HOME/mise/installs/github-sebastienrousseau-dotfiles/2.0.0"; }
  one="$HOME/mise/installs/github-sebastienrousseau-dotfiles/1.0.0/defaults"; mkdir -p "$one"
  CHEZMOI_SOURCE_DIR="$one" _dot_gen_source; CHEZMOI_SOURCE_DIR= _dot_gen_source'
assert_equals "0|release=1.0.0
release=2.0.0" "$RC|$OUT" "the one chezmoi's hook names, else the one found"

print_summary
