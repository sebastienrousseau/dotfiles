#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# An account in which nobody set up dotfiles, as on an image that brings dot:
# each command says that, and how to begin, and calls nothing a fault.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/no-dotfiles.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/bin" "$WORK/chezmoi" "$WORK/home/.local/bin" "$WORK/home/.config/zsh"

# The programs of the system, without zsh and chezmoi.
ln -sf /bin/* /usr/bin/* "${WORK:?}/bin/" 2>/dev/null
find "${WORK:?}/bin" \( -name 'zsh*' -o -name chezmoi \) -exec rm -f {} +
ln -sf "$(command -v python3)" "$WORK/bin/python3"
printf '#!/bin/sh\n[ "$1" != source-path ] || echo "%s/nowhere"\n' "$WORK" >"$WORK/chezmoi/chezmoi"
chmod +x "${WORK:?}/chezmoi/chezmoi"
HINT="no dotfiles are set up in this account; 'dot config init <github-user>' sets them up"

# here PATH COMMAND...: its status and words there, in one line for each.
here() {
  local path="$1" rc=0
  shift
  OUT="$(cd "$WORK/home" && env -i "${TRACE_ENV[@]}" HOME="$WORK/home" PATH="$path" TERM=dumb NO_COLOR=1 SHELL=/bin/bash "$@" 2>&1 </dev/null)" || rc=$?
  RC=$rc
}
dot() { here "$WORK/chezmoi:$WORK/bin" bash "$REPO_ROOT/bin/dot" "$@"; }

test_start "what_compares_has_nothing_to_compare"
dot doctor drift show
assert_equals "0" "$RC" "drift is no fault"
assert_contains "nothing to compare: $HINT" "$OUT" "and it says how to begin"
dot fleet drift show
assert_equals "0" "$RC" "nor in the fleet"
assert_contains "nothing to compare: $HINT" "$OUT" "in the same words"

test_start "without_chezmoi_it_says_the_same"
here "$WORK/bin" bash "$REPO_ROOT/bin/dot" config diff
assert_equals "127" "$RC" "what needs chezmoi stops"
assert_contains "$HINT" "$OUT" "and says how to begin"
mkdir -p "$WORK/home/.config/chezmoi"
here "$WORK/bin" bash "$REPO_ROOT/bin/dot" config diff
rmdir "$WORK/home/.config/chezmoi"
assert_contains "dot doctor fix installs it" "$OUT" "an account that had dotfiles misses chezmoi alone"

test_start "nothing_is_bundled"
here "$WORK/chezmoi:$WORK/bin" bash "$REPO_ROOT/scripts/ops/bundle.sh"
assert_equals "1" "$RC" "no bundle without files"
assert_contains "$HINT" "$OUT" "with the reason"

test_start "a_program_of_the_dotfiles_says_where_it_comes_from"
here "$WORK/chezmoi:$WORK/bin" bash -c '. "$1/lib/dot/sdk.sh"; . "$1/lib/dot/source-tree.sh"; dot_program_hint dot-ai-serve' _ "$REPO_ROOT"
assert_equals "comes with the dotfiles; $HINT" "$OUT" "as it has no repository of its own"

test_start "a_system_without_zsh_is_no_fault"
dot doctor status
assert_contains "Zsh installed" "$OUT" "it is looked for"
assert_not_contains "✗ Zsh installed" "$OUT" "and not missed"

test_start "the_doctor_reads_what_the_system_brings"
: >"$WORK/home/.config/zsh/.zshrc"
ln -s "$WORK/gone/claude" "$WORK/home/.local/bin/claude"
dot doctor
assert_contains "~/.config/zsh/.zshrc" "$OUT" "the .zshrc of its folder"
assert_contains "its program is gone, an update or a cleaner removed it; to repair it: dot ai install claude" "$OUT" "and names a program that is gone"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
