#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: structural
# The shell completions are build products (WP-B3.2, F19):
# tools/docs/gen_completions.py writes them at build, release and
# chezmoi-apply time, so a committed copy can only drift. This checks the
# repository state, which no run can show.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! git -C "$REPO_ROOT" rev-parse --git-dir >/dev/null 2>&1; then
  echo "SKIP: not a git checkout"
  echo "RESULTS:0:0:0"
  exit 0
fi

test_start "no_completion_script_is_tracked"
tracked="$(git -C "$REPO_ROOT" ls-files share/completions \
  defaults/dot_local/share/bash-completion/completions/dot \
  defaults/dot_local/share/zsh/completions/_dot.tmpl \
  defaults/dot_config/fish/completions/dot.fish \
  defaults/dot_config/nushell/completions.nu)"
assert_equals "" "$tracked" "none of the five generated scripts, nor the zsh stub, is tracked"

test_start "generated_scripts_are_ignored"
for rel in share/completions/bash/dot share/completions/zsh/_dot share/completions/fish/dot.fish \
  share/completions/nushell/completions.nu share/completions/powershell/dot.ps1; do
  assert_true "git -C '$REPO_ROOT' check-ignore -q '$rel'" "$rel is ignored"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
