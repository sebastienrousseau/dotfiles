#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# tools/docs/gen_settings.py writes the reference of every variable, key,
# option and installed file from docs/settings.toml and the code. It fails when
# the two disagree, so a new setting cannot ship without a line that says what
# it does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

GEN="$REPO_ROOT/tools/docs/gen_settings.py"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gen-settings.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# gen TREE ARG...: run the generator there. Sets RC and OUT, both streams.
gen() {
  RC=0
  OUT="$(python3 "$GEN" --root "$@" 2>&1)" || RC=$?
}

test_start "the_pages_are_current"
gen "$REPO_ROOT" --check
assert_equals "0:" "$RC:$OUT" "run python3 tools/docs/gen_settings.py after a setting changes"

# tree NAME: a small tree with one setting of each kind, its pages written.
tree() {
  T="$WORK/$1"
  local ref="$T/docs/manual/03-reference" page
  mkdir -p "$ref" "$T/docs/reference" "$T/lib/dot/data" "$T/defaults/dot_config" "$T/defaults/dot_local/bin"
  printf '%s\n' '[variables."Shell"]' 'DOT_COLOR = ["blue", "The colour of the prompt."]' \
    '[internal]' '"set by dot itself" = ["DOT_SELF"]' '[keys]' '"features.zsh" = "Installs zsh."' \
    '[files]' '".config/" = "Settings of programs."' '".local/bin/" = "Commands."' >"$T/docs/settings.toml"
  printf '%s\n' '# DOT_COMMENT is only talked about: $DOT_COMMENT' \
    'echo "${DOT_COLOR:-blue} $DOT_SELF"' >"$T/lib/dot/a.sh"
  printf 'features.zsh = true\n' >"$T/defaults/.chezmoidata.toml"
  printf 'flag|shell show|all|a||Show all\nflag|shell show|in|||Not in a folder\n' >"$T/lib/dot/data/commands.txt"
  : >"$T/defaults/dot_config/private_a.conf.tmpl"
  : >"$T/defaults/dot_local/bin/executable_hello"
  : >"$T/defaults/dot_local/bin/remove_old"
  printf '| `hello` | Says hello |\n' >"$T/docs/reference/SCRIPTS.md"
  for page in 02-config-files 03-environment 07-installed-files 08-options; do
    printf 'before\n<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->\n<!-- END GENERATED -->\nafter\n' >"$ref/$page.md"
  done
  ENVIRONMENT="$ref/03-environment.md" OPTIONS="$ref/08-options.md"
}

test_start "each_setting_reaches_its_page"
tree good
gen "$T" --check
assert_equals "1" "$RC" "a page without its table is stale"
assert_contains "03-environment.md is stale; run \`make generate\`" "$OUT" "and is named"
gen "$T"
assert_equals "0:" "$RC:$OUT" "the pages are written"
assert_file_contains "$ENVIRONMENT" '| `DOT_COLOR` | `blue` | The colour of the prompt. | `dot` |' "a variable"
assert_file_contains "$ENVIRONMENT" '| Set by dot itself | `DOT_SELF` |' "an internal one, with its reason"
assert_file_contains "$OPTIONS" '| `dot shell show` | `--all`, `-a` | Show all |' "an option"
assert_file_contains "$T/docs/manual/03-reference/02-config-files.md" '| `features.zsh` | `true` | Installs zsh. |' "a key"
assert_file_contains "$T/docs/manual/03-reference/07-installed-files.md" '| `~/.config/` | Settings of programs. |' "a file"
assert_file_contains "$ENVIRONMENT" 'after' "the rest of the page stays"
gen "$T" --check
assert_equals "0:" "$RC:$OUT" "and then the pages are current"

test_start "the_count_is_what_the_pages_say"
gen "$T" --coverage
assert_equals $'variables 2 2\noptions 2 2\nkeys 1 1\nfiles 1 1\nscripts 1 1' "$OUT" "everything is documented"
sed -i.bak '/--in/d' "$OPTIONS"
: >"$T/docs/reference/SCRIPTS.md"
gen "$T" --coverage
assert_contains "options 1 2" "$OUT" "a missing row is not counted"
assert_contains "Missing documentation: dot shell show --in in 08-options.md" "$OUT" "it is named"
assert_contains "Missing documentation: hello in SCRIPTS.md" "$OUT" "and so is a script"

# refused NAME MESSAGE: the tree $T fails the check and says MESSAGE.
refused() {
  gen "$T" --check
  assert_equals "1" "$RC" "$1 fails"
  assert_contains "gen_settings: $2" "$OUT" "and the message says what to add"
}

test_start "code_and_register_have_to_agree"
tree new-variable
echo 'echo "$DOTFILES_NEW"' >>"$T/lib/dot/a.sh"
refused "a new variable" "DOTFILES_NEW is read by lib/dot/a.sh but is not in docs/settings.toml"
tree unread
echo 'echo "${DOT_COLOR:-blue}"' >"$T/lib/dot/a.sh"
refused "a variable nothing reads" "DOT_SELF is in docs/settings.toml, but no code reads it"
tree default
echo 'echo "${DOT_COLOR:-red} $DOT_SELF"' >"$T/lib/dot/a.sh"
refused "another default" "DOT_COLOR: docs/settings.toml says blue, the code says red"
tree new-key
echo 'features.fish = false' >>"$T/defaults/.chezmoidata.toml"
refused "a new key" "features.fish is a key of defaults/.chezmoidata.toml but is not in docs/settings.toml"
tree read-flag
sed -i.bak 's/Installs zsh./Not read. It changes nothing./' "$T/docs/settings.toml"
gen "$T"
assert_equals "0:" "$RC:$OUT" "a flag nothing reads may say so"
echo '{{ if .features.zsh }}x{{ end }}' >"$T/defaults/dot_config/private_a.conf.tmpl"
refused "a flag that is read after all" "features.zsh is read by defaults/dot_config/private_a.conf.tmpl, but docs/settings.toml says it is not"
tree rust
mkdir -p "$T/defaults/dot_local/share/dot-x/src" "$T/defaults/dot_local/share/dot-x/tests"
echo 'let shade = env.var("DOT_SHADE");' >"$T/defaults/dot_local/share/dot-x/src/main.rs"
echo 'env.set("DOT_ONLY_TESTED")' >"$T/defaults/dot_local/share/dot-x/tests/screen.rs"
refused "a variable only Rust reads" "DOT_SHADE is read by defaults/dot_local/share/dot-x/src/main.rs but is not in docs/settings.toml"
assert_false "[[ '$OUT' == *DOT_ONLY_TESTED* ]]" "but not one only its tests set"
tree new-file
: >"$T/defaults/dot_newrc"
# shellcheck disable=SC2088 # the message shows the tilde
refused "a new file" "~/.newrc is installed but no line of docs/settings.toml covers it"
tree old-file
rm "$T/defaults/dot_config/private_a.conf.tmpl"
refused "a file that is gone" ".config/ is in docs/settings.toml, but nothing is installed there"

test_start "a_page_without_its_block_is_refused"
tree no-block
echo 'nothing here' >"$OPTIONS"
gen "$T"
assert_equals "1" "$RC" "it fails"
assert_contains "gen_settings: docs/manual/03-reference/08-options.md has no" "$OUT" "and names the page"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
