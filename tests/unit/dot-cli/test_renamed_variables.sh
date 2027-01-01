#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A variable with a new name (ADR-027) works under its old one for a release
# more: dot takes it over for all that it starts, and says so on a terminal.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../../framework/assertions.sh"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT

# A dot whose version command prints what reaches the scripts of the parts.
mkdir -p "$WORK/home"
# A file: the bash 3.2 of macOS reads nothing from `source <(...)`.
sed -n "/^_dot_renamed() {/,/^}/p; /^_dot_renamed [A-Z]/p" "$REPO_ROOT/bin/dot" >"$WORK/renamed.sh"
# seen ASSIGNMENT...: the variables in question, as a script that dot starts has them.
seen() {
  env -i HOME="$WORK/home" PATH="/usr/bin:/bin" "$@" bash -c '
    set -- --version
    . "$0"
    env | grep -E "^(DOT|DOTFILES)_(SECRET|SECRETS|FLEET|SECURITY)_" | LC_ALL=C sort' "$WORK/renamed.sh"
}

test_start "an_old_name_gives_its_value_to_the_new_one"
assert_equals "DOT_FLEET_HOSTS=/a b
DOT_SECRET_HOME=/s" "$(seen DOTFILES_FLEET_HOSTS="/a b" DOT_SECRETS_HOME=/s)" "and only the new one goes on"
assert_equals "DOT_FLEET_HOSTS=/new" "$(seen DOTFILES_FLEET_HOSTS=/old DOT_FLEET_HOSTS=/new)" "the new one wins"
assert_equals "" "$(seen)" "without either, nothing is set"

test_start "every_old_name_on_the_list_is_taken_over"
while read -r old new; do
  assert_equals "$new=x" "$(seen "$old=x")" "$old"
done < <(sed -nE 's/^"(DOT[A-Z_]+)" = \{ new = "([A-Z_]+)", until = .*/\1 \2/p' "$REPO_ROOT/schemas/cli/old-names.toml")

test_start "dot_reads_the_hosts_file_of_the_old_name"
printf '[hosts.alpha]\nssh = "u@alpha.test"\n' >"$WORK/fleet.toml"
out="$(HOME="$WORK/home" DOTFILES_FLEET_HOSTS="$WORK/fleet.toml" bash "$REPO_ROOT/bin/dot" fleet apply --dry-run 2>&1 </dev/null)" || true
assert_contains "u@alpha.test" "$out" "the plan names the host in it"

test_start "the_old_name_of_a_program_starts_the_new_one"
out="$(PATH="/usr/bin:/bin" bash "$REPO_ROOT/defaults/dot_local/bin/executable_dot-launch-or-focus" --help 2>&1)" || true
assert_contains "is now dot-session-focus" "$out" "and says its name"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
