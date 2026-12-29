#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# Regression for: e4c928d3 (v0.2.553: ~/Code's standard files became links into the standards clone)
# ~/Code holds plain copies of the released standards (decision D1,
# standards ADR 0007), never links into a clone, which can carry unreleased
# text. chezmoi seeds a missing file from defaults/Code and replaces a link
# with the released copy, but leaves a regular file to standards-sync, so
# an apply never rolls a newer release back.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi is not installed"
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
printf 'newer release\n' >"$HOME_DIR/Code/GEMINI.md"
printf '[data.features]\nmaintainer = true\n' >"$WORK/chezmoi.toml"

env -i DOTFILES_EXTERNALS=0 HOME="$HOME_DIR" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
  --source "$REPO_ROOT" --destination "$HOME_DIR" --persistent-state "$WORK/state" \
  apply --force --no-tty --exclude=scripts "$HOME_DIR/Code" >"$WORK/apply.log" 2>&1
rc=$?

test_start "apply_seeds_missing_and_linked_standards_as_copies"
bad=""
for f in "$REPO_ROOT"/defaults/Code/*.md; do
  [[ "$(basename "$f")" == GEMINI.md ]] && continue
  dst="$HOME_DIR/Code/$(basename "$f")"
  if [[ -L "$dst" || ! -f "$dst" ]] || [[ "$(cksum <"$f")" != "$(cksum <"$dst")" ]]; then bad+=" $(basename "$f")"; fi
done
assert_equals "0|" "$rc|$bad" "each missing or linked standard becomes a regular file with the released text"

test_start "apply_leaves_an_existing_copy_to_standards_sync"
assert_equals "file|newer release" \
  "$([[ -L "$HOME_DIR/Code/GEMINI.md" ]] && echo link || echo file)|$(cat "$HOME_DIR/Code/GEMINI.md")" \
  "a newer regular file is not rolled back to defaults/Code"

test_start "a_link_into_the_clone_is_replaced_not_written_through"
assert_equals "unreleased clone text" "$(cat "$CLONE/AGENTS.md")" "the clone is untouched"

test_start "the_ignore_list_renders_for_a_destination_not_yet_created"
# chezmoi's glob changes into the destination: on a fresh host it does not
# exist yet, and the rule must not break the whole ignore list.
missing_out="$(env -i DOTFILES_EXTERNALS=0 HOME="$HOME_DIR" PATH="$PATH" chezmoi --config "$WORK/chezmoi.toml" \
  --source "$REPO_ROOT" --destination "$WORK/not-yet" execute-template \
  <"$REPO_ROOT/defaults/.chezmoiignore.tmpl" 2>&1)"
missing_rc=$?
assert_equals "0|yes" \
  "$missing_rc|$(grep -qx '\.config/mise/config\.toml' <<<"$missing_out" && echo yes || echo no)" \
  "the ignore list renders in full"

printf 'RESULTS:%s:%s:%s\n' "$TESTS_RUN" "$TESTS_PASSED" "$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
