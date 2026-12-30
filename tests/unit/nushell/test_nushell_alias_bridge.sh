#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The aliases that Nushell takes over from bash do something in Nushell.
#
# env.nu asks bash for its aliases. One that stands for a bash function, such as
# ls for dot_ls, has nothing to run in Nushell, and hides the built-in ls.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

for tool in chezmoi nu; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "SKIP: $tool is not installed"
    echo "RESULTS:0:0:0"
    exit 0
  fi
done

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-nu.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
H="$W/home"
mkdir -p "$H/files"
echo apple >"$H/files/a.txt"
printf '[data]\nprofile = "laptop"\n' >"$W/settings.toml"
env -i HOME="$H" PATH="$PATH" DOTFILES_EXTERNALS=0 chezmoi --source "$REPO_ROOT/defaults" --config "$W/settings.toml" \
  --destination "$H" --persistent-state "$W/state.boltdb" archive --format tar --exclude scripts,externals \
  "$H/.config/nushell" "$H/.config/shell" 2>/dev/null | tar -xf - -C "$H"

# nu_says <line>: what a new Nushell of this home answers, and its status.
nu_says() {
  (cd "$H/files" && env -i HOME="$H" PATH="$PATH" TERM=xterm-256color DOTFILES_AI=0 \
    nu --config "$H/.config/nushell/config.nu" --env-config "$H/.config/nushell/env.nu" -c "$1") 2>"$W/err"
}

test_start "the_usual_names_work"
assert_equals "a.txt" "$(nu_says 'ls | get name | str join')" "ls is Nushell's own, with its table"
assert_equals "a.txt" "$(nu_says 'll | get name | path basename | where $it == a.txt | str join')" "ll lists too"
assert_equals "apple" "$(nu_says 'cat a.txt')" "cat prints a file"
nu_says 'du . | to json' >"$W/du"
assert_equals 0 "$?" "du answers"

test_start "no_alias_stands_for_a_function_of_bash"
nu_says 'scope aliases | get expansion | str join "\n"' >"$W/aliases"
assert_true "[[ $(wc -l <"$W/aliases") -gt 100 ]]" "the aliases of bash are there"
# The functions that the two files define, by their own word.
bash --norc --noprofile -c 'source "$1/90-ux-aliases.sh"; source "$1/91-ux-aliases-lazy.sh"; declare -F' _ "$H/.config/shell" 2>/dev/null |
  sed 's/^declare -f //' | LC_ALL=C sort -u >"$W/functions"
assert_true "grep -qx dot_ls '$W/functions'" "dot_ls is one of them"
assert_equals "" "$(cut -d' ' -f1 "$W/aliases" | LC_ALL=C sort -u | LC_ALL=C comm -12 - "$W/functions")" "none is the target of an alias"

test_start "a_program_is_asked_for_in_nushells_way"
assert_equals "" "$(grep '^command ' "$W/aliases")" "bash's \`command x\` is ^x"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
