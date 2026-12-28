#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# Every fish file parses, the templates once chezmoi has rendered them. With
# DOTFILES_REQUIRE_FISH=1 (CI's Lint / Fish) fish and chezmoi must be there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v fish >/dev/null 2>&1 || ! command -v chezmoi >/dev/null 2>&1; then
  if [[ "${DOTFILES_REQUIRE_FISH:-0}" == 1 ]]; then
    echo "fish and chezmoi are needed" >&2
    exit 1
  fi
  echo "SKIP: fish or chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home"

# parse FILE: what fish says is wrong with it; a template is rendered first.
parse() {
  local file="$1"
  if [[ "$file" == *.tmpl ]]; then
    HOME="$WORK/home" chezmoi execute-template --source "$REPO_ROOT/defaults" <"$file" >"$WORK/rendered.fish" 2>"$WORK/err" || {
      printf 'does not render: %s\n' "$(<"$WORK/err")"
      return
    }
    file="$WORK/rendered.fish"
  fi
  HOME="$WORK/home" fish --no-config --no-execute "$file" 2>&1
}

test_start "a_broken_fish_file_is_noticed"
printf 'function broken\n  echo {{ "x" }}\n' >"$WORK/broken.fish.tmpl"
assert_contains "Missing end" "$(parse "$WORK/broken.fish.tmpl")" "a function without its end"

test_start "every_fish_file_parses"
count=0 errors=""
while IFS= read -r file; do
  count=$((count + 1))
  said="$(parse "$file")"
  [[ -z "$said" ]] || errors+="${file#"$REPO_ROOT"/}: $said"$'\n'
done < <(find "$REPO_ROOT/defaults/dot_config/fish" \( -name '*.fish' -o -name '*.fish.tmpl' \) | sort)
assert_equals "" "$errors" "$count files, templates rendered"
assert_true "[[ $count -gt 30 ]]" "they were found"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
