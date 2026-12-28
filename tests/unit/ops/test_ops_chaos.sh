#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# scripts/ops/chaos.sh deletes the user's shell configuration on purpose: it
# does so only with --force, only the files it names, and says how to
# recover. Every run has a mktemp HOME.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CHAOS="$REPO_ROOT/scripts/ops/chaos.sh"
WORK="$(mktemp -d -t dot-chaos.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
H="$WORK/home"
mkdir -p "$H/.config/alacritty"
printf 'zsh\n' >"$WORK/zshrc"
ln -s "$WORK/zshrc" "$H/.zshrc"
printf 'starship\n' >"$H/.config/starship.toml"
printf 'alacritty\n' >"$H/.config/alacritty/alacritty.toml"
printf 'bash\n' >"$H/.bashrc"
chaos() {
  RC=0
  OUT="$(HOME="$H" NO_COLOR=1 bash "$CHAOS" "$@" 2>&1)" || RC=$?
}

test_start "chaos_requires_force"
for arg in "" --yes; do
  chaos ${arg:+"$arg"}
  assert_equals "1" "$RC" "'$arg' exits 1"
  assert_contains "intentionally break your dotfiles configuration" "$OUT" "warns"
  assert_contains "$CHAOS --force" "$OUT" "and says how to go on"
done
assert_equals "starship alacritty zsh bash" \
  "$(cat "$H/.config/starship.toml" "$H/.config/alacritty/alacritty.toml" "$H/.zshrc" "$H/.bashrc" | paste -sd' ' -)" \
  "every file is untouched"

test_start "chaos_force_breaks_only_its_targets"
chaos --force
assert_equals "0" "$RC" "exits 0"
assert_file_not_exists "$H/.config/starship.toml" "starship.toml is gone"
assert_file_not_exists "$H/.config/alacritty/alacritty.toml" "alacritty.toml is gone"
assert_false '[[ -L "$H/.zshrc" ]]' "the .zshrc link is gone"
assert_equals "zsh" "$(cat "$WORK/zshrc")" "but not the file it led to"
assert_equals "bash" "$(cat "$H/.bashrc")" "nor any other file"
assert_true '[[ -L "$H/.config/broken_symlink_test" && ! -e "$H/.config/broken_symlink_test" ]]' "a broken link appears"
assert_contains "dot doctor fix" "$OUT" "and the way back is shown"

print_summary
