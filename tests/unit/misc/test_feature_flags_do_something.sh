#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# test-kind: structural
# A feature flag is a promise: setting it changes something. waybar, mako,
# touch, t2 and surface were offered for months and read by nothing. Every
# flag must be read by a template or a script, every flag an example file
# offers must exist, and a computer whose own settings still hold a flag
# that is gone must get the same files as before.
# shellcheck disable=SC1091,SC2034
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/feature-flags.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" # chezmoi looks for files from here
DATA="$REPO_ROOT/defaults/.chezmoidata.toml"
GONE="waybar mako touch t2 surface"

# flags <file>: the names in its [features] table.
flags() {
  awk '/^\[/ { on = ($0 == "[features]"); next }
    on && /^[a-z0-9_]+[[:space:]]*=/ { sub(/[[:space:]]*=.*/, ""); print }' "$1"
}

test_start "every_flag_is_read"
unread=""
for flag in $(flags "$DATA"); do
  # A template says .features.NAME; the theme script asks for "NAME".
  grep -rqE --exclude='*.md' --exclude=.chezmoidata.toml \
    -e "^[^#]*(\.features\.$flag([^a-z0-9_]|$)|index [^}]*features \"$flag\"|get\(\"$flag\")" \
    "$REPO_ROOT/defaults" "$REPO_ROOT/install" "$REPO_ROOT/scripts/theme" ||
    unread+="$flag "
done
assert_equals "" "$unread" "no flag is offered that changes nothing"

test_start "the_list_of_flags_was_found"
assert_contains "linux_desktop" "$(flags "$DATA")" "the test reads the real table"

for example in "$REPO_ROOT"/templates/chezmoi-data/*.example; do
  test_start "example_offers_real_settings_$(basename "$example" .toml.example)"
  unknown=""
  for key in $(flags "$example"); do
    flags "$DATA" | grep -qx "$key" || unknown+="features.$key "
  done
  # The lines before the first table: names chezmoi's data has.
  for key in $(awk '/^\[/ { exit } /^[a-z_]+[[:space:]]*=/ { sub(/[[:space:]]*=.*/, ""); print }' "$example"); do
    grep -qE "^${key}[[:space:]]*=" "$DATA" || unknown+="$key "
  done
  while read -r table; do
    [[ "$table" == "[features]" ]] || unknown+="$table "
  done < <(grep -E '^\[' "$example")
  assert_equals "" "$unknown" "each value it holds is read"
done

if ! command -v chezmoi >/dev/null 2>&1; then
  test_skip "chezmoi is not installed"
  print_summary
  exit
fi

# rendered <settings file> <template>: what a computer with them gets; the
# list of flags that are on, which ~/.zshrc only records, is left out.
rendered() {
  chezmoi --source "$REPO_ROOT/defaults" --config "$1" --destination "$WORK/home" \
    --override-data '{"chezmoi":{"os":"linux"}}' execute-template <"$2" 2>&1 |
    grep -v '^export DOTFILES_FEATURES='
}

printf '[data.features]\nlinux_desktop = true\nniri = true\n' >"$WORK/new.toml"
cp "$WORK/new.toml" "$WORK/old.toml"
for flag in $GONE; do
  printf '%s = true\n' "$flag" >>"$WORK/old.toml"
done

# .chezmoi.toml.tmpl asks questions, so only `chezmoi init` renders it.
while IFS= read -r template; do
  test_start "renders_$(basename "$template" .tmpl)"
  new="$(rendered "$WORK/new.toml" "$template")"
  assert_not_contains "chezmoi: " "$new" "the template renders"
  test_start "old_settings_do_no_harm_$(basename "$template" .tmpl)"
  assert_equals "$new" "$(rendered "$WORK/old.toml" "$template")" "a flag that is gone changes nothing"
done < <(grep -rlE --include='*.tmpl' --exclude=.chezmoi.toml.tmpl '\.features\b' "$REPO_ROOT/defaults" "$REPO_ROOT/install")

print_summary
