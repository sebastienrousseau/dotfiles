#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# Antigravity's sign-in stays in the file that `dot ai login agy` made: each
# shell says so to agy, and only where that file is.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

W="$(mktemp -d "${TMPDIR:-/tmp}/dot-agy.XXXXXX")"
trap 'rm -rf "${W:?}"' EXIT
mkdir -p "$W/without" "$W/with/.gemini/antigravity-cli"
: >"$W/with/.gemini/antigravity-cli/antigravity-oauth-token-unified"

# told <shell> <home> <file>: what an agy started from that shell is told.
told() {
  env -i HOME="$2" PATH="$PATH" DOTFILES_DIR="$REPO_ROOT" "$1" -c \
    "source '$3'; sh -c 'echo \"[\$AGY_CLI_FORCE_FILE_TOKEN_STORAGE]\"'" 2>/dev/null
}

safety="$REPO_ROOT/defaults/dot_config/shell/05-core-safety.sh"
for shell in bash zsh; do
  command -v "$shell" >/dev/null 2>&1 || continue
  test_start "${shell}_keeps_the_sign_in_where_the_sandbox_reads_it"
  assert_equals "[1]" "$(told "$shell" "$W/with" "$safety")" "somebody signed in with dot ai login"
  assert_equals "[]" "$(told "$shell" "$W/without" "$safety")" "and nobody did"
done

if command -v fish >/dev/null 2>&1 && command -v chezmoi >/dev/null 2>&1; then
  test_start "fish_keeps_the_sign_in_where_the_sandbox_reads_it"
  printf '[data]\nprofile = "laptop"\n' >"$W/chezmoi.toml"
  env -i HOME="$W/without" PATH="$PATH" chezmoi --config "$W/chezmoi.toml" --source "$REPO_ROOT/defaults" \
    execute-template <"$REPO_ROOT/defaults/dot_config/fish/conf.d/env.fish.tmpl" >"$W/env.fish"
  assert_equals "[1]" "$(told fish "$W/with" "$W/env.fish")" "somebody signed in with dot ai login"
  assert_equals "[]" "$(told fish "$W/without" "$W/env.fish")" "and nobody did"
fi

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
