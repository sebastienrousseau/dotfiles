#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: e4c928d3 (v0.2.553: ~/Code's standard files became links into the standards clone)
# ~/Code holds plain copies of the released standards (decision D1,
# standards ADR 0007). A clone can carry unreleased text, so even when one
# exists where the old standards_repo default pointed, chezmoi installs
# defaults/Code's files and replaces a link into the clone with the file.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is needed to apply the files"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d -t code-standards.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
HOME_DIR="$WORK/home"
CLONE="$HOME_DIR/Code/Public/Python/standards"
mkdir -p "$CLONE"
for f in "$REPO_ROOT"/defaults/Code/*.md; do
  printf 'unreleased clone text\n' >"$CLONE/$(basename "$f")"
done
ln -s "$CLONE/AGENTS.md" "$HOME_DIR/Code/AGENTS.md"
: >"$WORK/chezmoi.toml"

env -i HOME="$HOME_DIR" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
  --source "$REPO_ROOT" --destination "$HOME_DIR" --persistent-state "$WORK/state" \
  apply --force --no-tty --exclude=scripts "$HOME_DIR/Code" >"$WORK/apply.log" 2>&1
rc=$?

test_start "apply_installs_every_standard_as_a_copy"
bad=""
for f in "$REPO_ROOT"/defaults/Code/*.md; do
  dst="$HOME_DIR/Code/$(basename "$f")"
  if [[ -L "$dst" || ! -f "$dst" ]] || ! cmp -s "$f" "$dst"; then bad+=" $(basename "$f")"; fi
done
assert_equals "0|" "$rc|$bad" "each ~/Code standard is a regular file with the released text"

test_start "a_link_into_the_clone_is_replaced_not_written_through"
assert_equals "unreleased clone text" "$(cat "$CLONE/AGENTS.md")" "the clone is untouched"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
