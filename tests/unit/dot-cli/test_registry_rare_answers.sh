#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# Modules when a step fails half way, and the file that names the registry in
# each form a person can have given it. No registry is asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# ── an archive ───────────────────────────────────────────────────────────────
test_start "a_broken_archive_stops_an_install"
with_functions plugins/cli/libexec/registry.sh _registry_extract 'ui_err() { echo "$2"; }; echo no archive >a; mkdir x; rc=0
  _registry_extract a x 2>/dev/null || rc=$?; echo "$rc ${_REGISTRY_MODULE_ROOT:-no root}"'
assert_equals "0|1 no root" "$RC|$OUT" "before anything of it is used"

test_start "an_install_names_the_folder_with_what_it_replaced"
change='source "$ROOT/plugins/cli/libexec/registry/registry-change.sh"; _registry_state_dir() { echo "$HOME/state"; }; ui_info() { echo "$1: $2"; }; '
with_lib lib/dot/sdk.sh "$change"'_registry_change_edited() { echo .rc; }; echo mine >.rc; _registry_install_save root mod; cat state/replaced/mod.*/.rc'
assert_equals "0|Saved: the files this replaces are in $H/state/replaced/mod.
mine" "$RC|$(sed 's/mod\..*/mod./' <<<"$OUT")" "where the copy is"
with_lib lib/dot/sdk.sh "$change"'_registry_change_edited() { echo .rc; }; _registry_install_save root mod; ls -A'
assert_equals "0|" "$RC|$OUT" "and nothing when it replaces nothing"

# ── what a module's commands are checked against ─────────────────────────────
proof='source "$ROOT/plugins/cli/libexec/registry/registry-run.sh"; _registry_url() { echo https://r.invalid/i.json; }
  _registry_cache_file() { echo "$HOME/index"; }; echo a >archive; echo i >index; echo s >index.minisig; '
test_start "an_installed_module_keeps_what_it_is_checked_against"
with_lib lib/dot/sdk.sh "$proof"'_registry_keep_proof archive mod; cd mod/proof; cat module.tar.gz index.json index.json.minisig url'
assert_equals "0|a
i
s
https://r.invalid/i.json" "$RC|$OUT" "the archive, the index, its signature and where they came from"
for gone in archive index; do
  with_lib lib/dot/sdk.sh "$proof"'rm '"$gone"'; rc=0; _registry_keep_proof archive mod 2>/dev/null || rc=$?; echo "$rc"; ls mod/proof | grep -c url || true'
  assert_equals "0|1
0" "$RC|$OUT" "without the $gone it fails"
done
with_lib lib/dot/sdk.sh "$proof"': >mod; rc=0; _registry_keep_proof archive mod 2>/dev/null || rc=$?; echo "$rc"'
assert_equals "0|1" "$RC|$OUT" "and without a folder to keep it in"

# ── the file that names the registry ─────────────────────────────────────────
url='source "$ROOT/plugins/cli/libexec/registry/registry-url.sh"; mkdir -p .config/dotfiles; toml=.config/dotfiles/registry.toml; '
test_start "a_registry_file_without_a_url_keeps_its_other_lines"
with_lib lib/dot/sdk.sh "$url"'echo "# mine" >"$toml"; _registry_set_url https://new.invalid/ >/dev/null; cat "$toml"; ls -A .config/dotfiles'
assert_equals '0|url = "https://new.invalid/"
# mine
registry.toml' "$RC|$OUT" "below the new one"

test_start "a_registry_file_that_is_linked_to_is_found"
with_lib lib/dot/sdk.sh "$url"'ln -s /somewhere/else.toml "$toml"; _registry_url_file; ln -sf beside.toml "$toml"; _registry_url_file
  ln -sf two "$toml"; ln -s registry.toml .config/dotfiles/two; _registry_url_file'
assert_equals "0|/somewhere/else.toml
$H/.config/dotfiles/beside.toml
$H/.config/dotfiles/registry.toml" "$RC|$OUT" "by its full path, from beside the link, and a circle of two ends where it began"

test_start "a_registry_file_that_cannot_be_written_is_left"
with_lib lib/dot/sdk.sh "$url"'mktemp() { return 1; }; rc=0; _registry_url_write https://new.invalid/ "$HOME/$toml" || rc=$?; echo "$rc"; ls -A .config/dotfiles'
assert_equals "0|1" "$RC|$OUT" "it fails when there is no room beside it"
with_lib lib/dot/sdk.sh "$url"'echo old >"$toml"; cp() { return 1; }; rc=0; _registry_url_write https://new.invalid/ "$HOME/$toml" || rc=$?; echo "$rc"; cat "$toml"; ls -A .config/dotfiles'
assert_equals "0|1
old
registry.toml" "$RC|$OUT" "or its mode cannot be kept, and nothing is left beside it"

test_start "a_check_of_all_modules_says_when_there_is_none"
all='_registry_require_jq() { :; }; _registry_data_dir() { echo "$HOME/m"; }; ui_info() { echo none; }; _registry_verify_module() { echo "$1"; [[ "$1" != bad ]]; }; '
with_functions plugins/cli/libexec/registry/registry-verify.sh _registry_verify "$all"'_registry_verify; mkdir -p m/bad m/good m/half; : >m/bad/installed.json; : >m/good/installed.json
  rc=0; _registry_verify || rc=$?; echo "$rc"'
assert_equals "0|none
bad
good
1" "$RC|$OUT" "and one bad module does not hide the next"

print_summary
