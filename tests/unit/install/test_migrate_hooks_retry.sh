#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# The hooks that run install/migrate/ after an apply, with the real chezmoi
# on a scratch source: what could not be done at one apply is done at a
# later one, and what is done is not done twice.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! chezmoi --version >/dev/null 2>&1; then
  test_skip "chezmoi is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-hooks.XXXXXX")" && pwd)" # pwd drops a doubled slash
trap 'rm -rf "${WORK:?}"' EXIT
H="$WORK/home"
SRC="$WORK/src"
mkdir -p "$H/.config/mise" "$H/Code" "$WORK/bin" "$SRC/defaults" "$SRC/install"
echo defaults >"$SRC/.chezmoiroot"
printf '[features]\nmaintainer = true\n' >"$SRC/defaults/.chezmoidata.toml"
cp -R "$REPO_ROOT/install/migrate" "$SRC/install/migrate"
cp "$REPO_ROOT"/defaults/run_*retire-mise-tools.sh.tmpl "$REPO_ROOT"/defaults/run_*link-standards.sh.tmpl "$SRC/defaults/"
echo standards >"$H/Code/GEMINI.md"
CFG="$H/.config/mise/config.toml"
printf '[tools]\nnode = "24"\nkiro-cli = "latest"\n' >"$CFG"
ln -s "$(command -v chezmoi)" "$WORK/bin/chezmoi"

# mise_that BODY: a stub mise that counts its calls and runs BODY.
mise_that() {
  printf '#!/usr/bin/env bash\necho call >>"%s"\n%s\n' "$WORK/calls" "$1" >"$WORK/bin/mise"
  chmod +x "${WORK:?}/bin/mise"
}
apply() {
  OUT="$(env -i HOME="$H" PATH="$WORK/bin:/usr/bin:/bin" TERM=dumb \
    chezmoi --source "$SRC" apply --force --no-tty 2>&1)"
}
calls() { grep -c . "$WORK/calls" 2>/dev/null; }

test_start "a_retired_tool_is_removed_at_a_later_apply"
mise_that 'exit 1'
apply
assert_contains "could not remove kiro-cli" "$OUT" "mise refuses at the first apply"
mise_that 'new="$(grep -v kiro-cli "$MISE_GLOBAL_CONFIG_FILE")"; printf "%s\n" "$new" >"$MISE_GLOBAL_CONFIG_FILE"'
apply
assert_contains "removed kiro-cli" "$OUT" "the next one removes it"
assert_equals '[tools]|node = "24"' "$(paste -sd'|' "$CFG")" "and nothing else"
apply
assert_equals "2|" "$(calls)|$OUT" "after that mise is not called and nothing is printed"

test_start "the_gemini_rules_are_linked_when_the_cli_comes_later"
assert_false "[[ -e '$H/.gemini' ]]" "no Gemini CLI so far, and none made up"
mkdir -p "$H/.gemini"
apply
assert_equals "$H/Code/GEMINI.md" "$(readlink "$H/.gemini/GEMINI.md")" "linked at the first apply after it"
mkdir "$H/.gemini/config"
apply
assert_equals "$H/Code/GEMINI.md" "$(readlink "$H/.gemini/config/GEMINI.md")" "so is Antigravity's"
rm "$H/.gemini/GEMINI.md"
echo own >"$H/.gemini/GEMINI.md"
apply
assert_equals "own|" "$(cat "$H/.gemini/GEMINI.md")|$OUT" "a file of your own stays, without a word at every apply"

print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
