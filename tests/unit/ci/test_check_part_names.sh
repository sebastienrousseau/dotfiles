#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/check-part-names.py on a small checkout, with one name of each kind
# wrong at a time, and `dot <part> --version` from the real program.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t part-names.XXXXXX)"
trap 'rm -rf "${WORK:?}"' EXIT
C="$WORK/checkout"

# fresh: a checkout whose names all follow.
fresh() {
  rm -rf "${C:?}"
  mkdir -p "$C"/{schemas/cli,docs,lib,bin,plugins,scripts} "$C"/defaults/dot_local/{bin,share/dot-ai}
  printf '{"domains":[{"name":"ai"},{"name":"secret"},{"name":"cli"}]}\n' >"$C/schemas/cli/domains.json"
  : >"$C/schemas/cli/old-names.toml"
  printf 'dotfiles_version = "0.2.10"\n' >"$C/defaults/.chezmoidata.toml"
  printf '[variables."A"]\nDOT_AI_PORT = ["1", "x"]\nDOTFILES_PROFILE = ["", "x"]\nDOT_LOG_LEVEL = ["", "x"]\n[internal]\n"x" = ["DOT_SECRET_HOME"]\n' >"$C/docs/settings.toml"
  : >"$C/defaults/dot_local/bin/executable_dot-ai-gateway"
  printf 'state="$HOME/.local/state/dot/ai"\n' >"$C/lib/a.sh"
  printf 'Use dot ai, or the dot CLI. Get-DotAi is a cmdlet.\n' >"$C/docs/a.md"
}
judge() { python3 -B "$REPO_ROOT/tools/ci/check-part-names.py" "$C" 2>&1; }

test_start "part_names_made_from_the_word_pass"
fresh
judge >"$WORK/out" && rc=0 || rc=$?
assert_equals "0" "$rc" "$(cat "$WORK/out")"

test_start "part_names_what_has_none_is_left_alone"
sed -i.bak 's/^DOTFILES_PROFILE/EDITOR = ["", "x"]\nDOTFILES_PROFILE/' "$C/docs/settings.toml" && rm "$C/docs/settings.toml.bak"
printf '\377\376 DotAI' >"$C/docs/picture.md"
judge >"$WORK/out" && rc=0 || rc=$?
assert_equals "0" "$rc" "a variable of others, and a file that is no text: $(cat "$WORK/out")"
rm "$C/docs/picture.md"

test_start "part_names_of_each_kind_are_judged"
: >"$C/defaults/dot_local/bin/executable_dot-ai-tui"
: >"$C/defaults/dot_local/bin/executable_dot-focus.tmpl"
printf 'cache="${XDG_CACHE_HOME:-x}/dot-ai/a"\n' >"$C/bin/b.sh"
printf '[variables."A"]\nDOTFILES_AI_PORT = ["1", "x"]\nDOT_SECRETS_HOME = ["1", "x"]\n[internal]\n' >"$C/docs/settings.toml"
printf 'Open Dot AI. DotAI is new.\n' >"$C/docs/a.md"
assert_equals 'part names: dot-ai-tui: "tui" says how it is made
part names: dot-focus: "focus" is no part
part names: DOTFILES_AI_PORT: it belongs to dot ai: DOT_AI_...
part names: DOT_SECRETS_HOME: it belongs to dot secret: DOT_SECRET_...
part names: state/dot-ai: its folder is dot/ai
part names: docs/a.md: Dot AI: in a text it is dot and the word, in small letters
part names: docs/a.md: DotAI: in a text it is dot and the word, in small letters' "$(judge)" "each is named with its reason"

test_start "part_names_an_old_name_has_an_end"
fresh
: >"$C/defaults/dot_local/bin/executable_dot-ai-tui"
printf '"dot-ai-tui" = { new = "dot-ai", release = "0.2.11" }\n' >"$C/schemas/cli/old-names.toml"
judge >/dev/null && rc=0 || rc=$?
assert_equals "0" "$rc" "before its release it may stay"
printf 'dotfiles_version = "0.2.11"\n' >"$C/defaults/.chezmoidata.toml"
assert_equals "part names: dot-ai-tui: it becomes dot-ai in 0.2.11, and this is 0.2.11" "$(judge)" "in its release it may not"
rm "$C/defaults/dot_local/bin/executable_dot-ai-tui"
printf '"dot-ai-tui" = { kept = "x" }\n' >"$C/schemas/cli/old-names.toml"
assert_equals "part names: dot-ai-tui: nothing has this name any more; take it out of old-names.toml" "$(judge)" "and one that is gone leaves the list"

test_start "part_names_an_old_name_is_read_for_one_release_more"
fresh
printf '"DOTFILES_AI_X" = { new = "DOT_AI_X", until = "0.2.12" }\n' >"$C/schemas/cli/old-names.toml"
judge >/dev/null && rc=0 || rc=$?
assert_equals "0" "$rc" "it stays on the list after the change"
printf 'dotfiles_version = "0.2.12"\n' >"$C/defaults/.chezmoidata.toml"
assert_equals "part names: DOTFILES_AI_X: read until 0.2.12, and this is 0.2.12; take out what reads it, and this entry" "$(judge)" "and then goes"

test_start "part_prints_its_name_and_version"
export HOME="$WORK/home" XDG_CACHE_HOME="$WORK/home/.cache"
mkdir -p "$HOME"
version="$(bash "$REPO_ROOT/bin/dot" --version)"
assert_equals "dot-ai ${version#dot }|dot-top ${version#dot }" \
  "$(bash "$REPO_ROOT/bin/dot" ai --version)|$(bash "$REPO_ROOT/bin/dot" top -V)" "in one line"
bash "$REPO_ROOT/bin/dot" ai list --version >/dev/null 2>&1 && rc=0 || rc=$?
assert_equals "64" "$rc" "a command of a part has no version of its own"

echo ""
print_summary
