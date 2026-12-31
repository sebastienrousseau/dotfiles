#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The commands of dot when they are asked wrongly or stand on something that is
# not there. A person who mistypes gets the usage and a status that says so; a
# file that is a link stays one; nothing is reported as done that was not.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# run PROGRAM ARGS...: a script of the repository as dot starts it, in a new
# home; sets OUT and RC.
run() {
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  RC=0
  OUT="$(cd "$H" && HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_STATE_HOME="$H/state" XDG_DATA_HOME="$H/data" XDG_CACHE_HOME="$H/.cache" \
    XDG_RUNTIME_DIR="$H" NO_COLOR=1 DOTFILES_NONINTERACTIVE=1 "$BASH" "$REPO_ROOT/$1" "${@:2}" 2>&1 </dev/null)" || RC=$?
}
# refused STATUS TEXT WHAT: the last run ended with STATUS and said TEXT.
refused() {
  assert_equals "$1" "$RC" "$3: status $1"
  assert_contains "$2" "$OUT" "$3: and says why"
}

test_start "a_wrong_word_gets_the_usage"
run plugins/system/libexec/system/host.sh extra
refused 64 "unexpected argument 'extra'" "dot system show"
run plugins/system/libexec/system/icloud.sh status --jsn
refused 2 "usage: dot system icloud status" "dot system icloud"
run plugins/fleet/libexec/posture.sh verify --frob
refused 64 "unknown option: --frob" "dot fleet posture verify"
run bin/dot agent mode set plan --frob
refused 64 "unknown option" "dot agent mode set"
with_functions plugins/ai/libexec/ai/watch-service.sh ai_status_watch 'dot_usage_error() { echo "$1"; exit 64; }; ai_status_watch --watch --json'
refused 64 "--watch takes no other option" "dot ai status --watch"
with_functions plugins/ai/libexec/ai.sh _ai_bridge_args 'ui_err() { echo "$*"; }; _ai_bridge_args --style'
refused 64 "--style needs the name of a pattern" "dot ai claude --style"
with_functions plugins/agent/libexec/sandbox.sh _agent_sandbox_choice 'dot_usage_error() { echo "$1"; exit 64; }; _agent_sandbox_choice --sandbx'
refused 64 "unknown option: --sandbx" "the choice of a sandbox"

test_start "posture_without_a_verb_shows_it"
run plugins/fleet/libexec/posture.sh --json
assert_equals "posture" "$(jq -r '.schema | split("/")[1] | split(".")[0]' <<<"$OUT" 2>/dev/null)" "options alone are for show"

test_start "a_linked_registry_file_stays_a_link"
with_lib plugins/cli/libexec/registry/registry-url.sh 'mkdir -p .config/dotfiles real; echo "url = \"https://old.invalid\"" >real/registry.toml
  ln -s ../../real/second .config/dotfiles/registry.toml; ln -s registry.toml real/second
  ui_ok() { :; }; _registry_set_url https://new.invalid/r.json; cat real/registry.toml; readlink .config/dotfiles/registry.toml real/second'
assert_equals '0|url = "https://new.invalid/r.json"
../../real/second
registry.toml' "$RC|$OUT" "the file at the end of the links is written"

test_start "a_rust_plugin_gets_its_program"
with_functions plugins/cli/libexec/new.sh "_render _write_plugin" 'NAME=zebra VERSION=1.2.3 LANG_CHOICE=rust TEMPLATES="$ROOT/plugins/cli/templates"
  _write_plugin "$HOME/p"; cd p; find . -type f | sort; grep -h "^name" Cargo.toml; grep -c "1\.2\.3" dot-plugin.toml; grep -rn "@NAME@\|@VERSION@" . || true'
assert_equals '0|./Cargo.lock
./Cargo.toml
./dot-plugin.toml
./dot-zebra
./src/main.rs
name = "dot-zebra"
1' "$RC|$OUT" "with its name and version in it"

test_start "an_agent_whose_hooks_fail_is_reported"
with_functions plugins/cli/libexec/hook-install.sh "main hi_parse hi_default_agents" 'DRY_RUN=0 LEFT=0 AGENTS=(); jq() { :; }; mkdir .claude .codex
  hi_agent() { echo "$2 $1"; [[ "$1" != claude ]]; }; main install'
assert_equals "3|install claude
install codex" "$RC|$OUT" "status 3, after the others had their turn"

test_start "a_pin_that_cannot_be_kept_is_not_moved"
with_lib plugins/ai/libexec/ai/ai-update.sh 'mkdir -p "$HOME/co/${_AI_CONF_D_SOURCE%/*}"; echo "bat = 1" >"co/$_AI_CONF_D_SOURCE"
  _ai_pin_checkout() { echo "$HOME/co"; }; _ai_pin_write() { echo written; }; ui_info() { echo "$*"; }; cp() { return 1; }
  rc=0; _ai_pin_move bat 1 2 || rc=$?; echo "$rc"; cat "co/$_AI_CONF_D_SOURCE"'
assert_equals "0|1
bat = 1" "$RC|$OUT" "the way back comes first"

# ── checking the shell files ─────────────────────────────────────────────────
lint='has_command() { :; }; ui_section() { :; }; ui_err() { echo "$*"; }; ui_ok() { echo "ok $*"; }; ui_info() { :; }; ui_warn() { :; }
  SHELLCHECK_ARGS=() SHFMT_ARGS=(-i 2) files=(a) total=1 sc_part=unknown fmt_part=unknown; shellcheck() { return 3; }; shfmt() { return 4; }'
test_start "a_checker_that_breaks_is_not_a_pass"
with_functions plugins/config/libexec/lint.sh "_lint_shellcheck _lint_shfmt" "$lint; SHELLCHECK_ARGS=(-x); _lint_shellcheck; _lint_shfmt; echo \"\$sc_part \$fmt_part\""
assert_contains "shellcheck stopped with status 3 and no answer" "$OUT" "shellcheck"
assert_contains "shfmt stopped with status 4 and no answer" "$OUT" "shfmt"
assert_contains "unknown unknown" "$OUT" "and neither counts as checked"
with_functions plugins/config/libexec/lint.sh _lint_fix "$lint; _lint_fix src"
assert_equals "1" "$RC" "a fix that could not look fails"
assert_contains "nothing was changed" "$OUT" "and says so"

# ── words that dot looks up ──────────────────────────────────────────────────
test_start "help_finds_a_shortcut_by_its_name"
run bin/dot help syn
assert_equals "0" "$RC" "it succeeds"
assert_contains "short for dot config sync" "$OUT" "with what it is short for"
run bin/dot help config sync
long="$OUT"
run bin/dot help sync
assert_equals "0|dot sync is short for dot config sync

$long" "$RC|$OUT" "its whole name gets the help of what it is short for"
with_lib lib/dot/names.sh '_DOT_SRC="$ROOT"; source "$ROOT/lib/dot/help.sh"; _dot_table_load; _dot_help_spelling zebra stripes'
assert_equals "1|" "$RC|$OUT" "and a word it does not know has no help"

test_start "a_user_command_that_succeeds_ends_dot"
mkdir -p "$WORK/user/.config/dotfiles/commands"
echo 'echo "mine $*"' >"$WORK/user/.config/dotfiles/commands/zebra.sh"
RC=0
OUT="$(HOME="$WORK/user" XDG_CONFIG_HOME="$WORK/user/.config" DOT_ALLOW_PATH_PLUGINS=1 "$BASH" "$REPO_ROOT/bin/dot" zebra a b 2>/dev/null </dev/null)" || RC=$?
assert_equals "0|mine a b" "$RC|$OUT" "nothing is said after it"

# ── the shell plugin ─────────────────────────────────────────────────────────
test_start "the_history_of_a_home_is_counted"
with_lib lib/dot/sdk.sh 'printf ": 1700000000:0;git status\n: 1700000001:0;git log\n" >.zsh_history; unset HISTFILE; "$BASH" "$ROOT/bin/dot" shell history list'
assert_equals "0" "$RC" "it succeeds"
assert_contains "git" "$OUT" "with the commands of its history"

test_start "aliases_without_their_script_name_what_is_missing"
with_functions plugins/shell/libexec/aliases.sh "alias_manifest_path emit_alias_manifest" 'require_source_dir() { echo "$HOME/src"; }; die() { echo "$1"; exit 1; }; emit_alias_manifest'
assert_equals "1|Alias manifest script not found: $H/src/plugins/shell/libexec/aliases-manifest.sh" "$RC|$OUT" "the script"
with_functions plugins/shell/libexec/aliases-cheatsheet.sh pick_alias 'printf "ll\tls -l\t/x/\n" >m; tmp_manifest=m; pick_alias zz; echo "[$REPLY]"; pick_alias ll; echo "[$REPLY]"'
assert_equals "0|[]
[ls -l]" "$RC|$OUT" "and an alias that is not there stands for nothing"

# ── the source tree ──────────────────────────────────────────────────────────
test_start "a_source_behind_a_link_is_named_by_its_real_path"
links='mkdir -p real/src; ln -s real link; dir="$HOME/link/src"; hidden=" "; command() { [[ "$hidden" == *" $2 "* ]] && return 1; builtin command "$@"; }'
with_lib lib/dot/sdk.sh "$links"'; _dot_sdk_real_path; echo "$dir"; dir="$HOME/link/src"; hidden=" realpath "; _dot_sdk_real_path; echo "$dir"'
assert_equals "0|$H/real/src
$H/real/src" "$RC|$OUT" "with realpath, and with readlink"

# ── iCloud ───────────────────────────────────────────────────────────────────
test_start "icloud_says_why_nothing_was_linked"
with_functions plugins/system/libexec/system/icloud.sh "_icloud_text _icloud_decisions" '_icloud_text "" "iCloud Drive is off"; _icloud_text "" "kill-switch file"
  _icloud_render() { :; }; _icloud_decisions 1; _icloud_decisions 0'
assert_equals '0|iCloud links: skipped (iCloud Drive is off)
iCloud links: opted out (kill-switch file)
{"schema":"system/icloud.v1","supported":false}
iCloud links: macOS only' "$RC|$OUT" "in words and as JSON"

# ── themes ───────────────────────────────────────────────────────────────────
test_start "a_theme_from_a_system_wallpaper_says_so"
with_functions plugins/theme/libexec/switch.sh "load_own_sources wallpaper_source" 'printf "[themes.sea-dark]\nsource = \"system\"\n[themes.dog-dark]\nsource = \"/p.heic\"\n" >own
  dot_theme_own_file() { echo own; }; load_own_sources; for f in sea dog cat; do wallpaper_source "$f"; echo "$REPLY"; done'
assert_equals "0|System
Custom
Shipped" "$RC|$OUT" "and one of your own, and one of the release"

test_start "without_a_pair_of_themes_the_default_is_set"
with_functions plugins/theme/libexec/switch/picker.sh "switch_family toggle_theme" 'DEFAULT_DARK=maui-dark; set_theme() { echo "$1"; }; current_theme() { echo "$NOW"; }
  theme_family() { echo x; }; paired_families() { :; }; NOW=odd; switch_family; for NOW in odd sea-dark sea-light; do toggle_theme; done'
assert_equals "0|maui-dark
maui-dark
sea-light
sea-dark" "$RC|$OUT" "for a family, and for a toggle from a theme with neither end"

test_start "a_missing_frame_falls_back_to_the_picture"
with_functions plugins/theme/libexec/wallpaper-sync.sh _ws_magick_heic 'mkdir w; magick() { : >t-0.png; : >t-1.png; }; _ws_magick_heic a.heic t.png w/a.png 7; _ws_magick_heic a.heic t.png w/a.png 1; ls w'
assert_equals "0|w/a.png
w/a-1.png
a-0.png
a-1.png" "$RC|$OUT" "a frame that is there is named"

test_start "an_agent_mode_without_a_known_sandbox_is_a_failure"
with_functions plugins/agent/libexec/agent.sh _agent_mode_current '_agent_current_profile() { echo ask; }; _agent_profile_exists() { :; }
  dot_agent_session_log() { :; }; ui_header() { :; }; ui_ok() { :; }; ui_fail() { echo "$1 $2"; }; _agent_profile_field() { :; }
  dot_sandbox_setting() { return 1; }; rc=0; _agent_mode_current || rc=$?; echo "$rc"
  dot_sandbox_setting() { echo on; }; rc=0; _agent_mode_current || rc=$?; echo "$rc"'
assert_equals "0|Sandbox unknown
1
0" "$RC|$OUT" "and one with it is not"

test_start "a_masked_word_is_known_from_a_plain_one"
with_functions plugins/agent/libexec/agent.sh _agent_is_masked 'for word in "***" "KEY=***" "Bearer: ***" "**" "a***"; do ! _agent_is_masked run "$word" || echo "$word"; done'
assert_equals "0|***
KEY=***
Bearer: ***" "$RC|$OUT" "a command with one is not run again"

test_start "a_prompt_is_not_taken_for_a_misspelt_agent"
near='source "$ROOT/lib/dot/ai-roster.sh"; for words in "claud" "Claud" "claud|fix this" "claud|it" "claud|a|b c"; do IFS="|" read -ra word <<<"$words"
  rc=0; _ai_refuse_near_agent "${word[@]}" 2>/dev/null || rc=$?; echo "$rc"; done'
with_functions plugins/ai/libexec/ai/ai-commands.sh _ai_refuse_near_agent "$near"
assert_equals "0|0
1
0
1
1" "$RC|$OUT" "only a name in small letters, alone or before one quoted prompt"

test_start "an_update_of_an_unknown_tool_is_a_failure"
with_functions plugins/ai/libexec/ai/ai-commands.sh _ai_update 'dot_apply_yes_flag() { :; }; ai_update_todo() { echo "no $1"; return 1; }; rc=0; _ai_update nope || rc=$?; echo "$rc"'
assert_equals "0|no nope
1" "$RC|$OUT" "not an update with nothing to do"

test_start "an_editor_is_started_with_its_options_or_by_its_path"
editor='mkdir "my tools"; printf "#!/bin/sh\necho \"\$# \$*\"\n" >"my tools/ed"; chmod +x "my tools/ed"; cp "my tools/ed" ed; require_source_dir() { echo /src; }; '
with_functions plugins/config/libexec/config.sh cmd_edit "$editor"'EDITOR="$HOME/ed --wait" cmd_edit'
assert_equals "0|2 --wait /src" "$RC|$OUT" "the words after its name are options"
with_functions plugins/config/libexec/config.sh cmd_edit "$editor"'EDITOR="$HOME/my tools/ed" cmd_edit'
assert_equals "0|1 /src" "$RC|$OUT" "a blank in its path is no option"

test_start "a_timing_in_a_terminal_needs_python"
python='require_source_dir() { echo /src; }; ui_err() { echo "$2"; }; python3() { :; }; '
with_functions plugins/doctor/libexec/doctor.sh cmd_load_bench_pty "$python"'command() { return 1; }; cmd_load_bench_pty'
assert_equals "1|--pty needs python3: install it, or use dot doctor perf --ready" "$RC|$OUT" "and says so without it"
with_functions plugins/doctor/libexec/doctor.sh cmd_load_bench_pty "$python"'exec() { echo "$*"; }; cmd_load_bench_pty --runs 3'
assert_equals "0|python3 /src/bin/dot-load-benchmark-pty --runs 3" "$RC|$OUT" "with it the timing starts"

test_start "a_server_that_is_off_is_not_shown_as_on"
if command -v jq >/dev/null 2>&1; then
  with_functions plugins/mcp/libexec/mcp.sh _mcp_registry 'resolve_chezmoi_source_dir() { echo /src; }; ui_header() { :; }; ui_info() { echo "info $1 $2"; }; ui_ok() { echo "ok $1 $2"; }
    echo "{\"servers\": {\"a\": {\"enabled\": false, \"transport\": \"stdio\"}, \"b\": {\"transport\": \"http\", \"url\": \"u\"}}}" >r.json
    MCP_REGISTRY_CONFIG=r.json _mcp_registry'
  assert_equals "0|info a off, stdio -> local
ok b http -> u" "$RC|$OUT" "and one that says nothing is on"
else
  test_skip "jq is not installed"
fi

test_start "a_style_needs_a_name_that_is_one"
with_lib plugins/ai/libexec/ai/pattern-file.sh 'for name in "" ../x a/b .x plain; do rc=0; ai_pattern_file /p "$name" || rc=$?; echo "$rc"; done'
assert_equals "0|1
1
1
1
/p/plain.md
0" "$RC|$OUT" "not a path, nor a hidden file"

test_start "the_wallpaper_is_for_the_theme_of_the_source_that_is_named"
with_lib tests/framework/assertions.sh 'mkdir -p co/defaults .dotfiles; echo defaults >co/.chezmoiroot
  echo "theme = \"nowhere-dark\"" >co/defaults/.chezmoidata.toml; echo "theme = \"other-dark\"" >.dotfiles/.chezmoidata.toml
  unset CHEZMOI_SOURCE_DIR; export DOTFILES_THEME_SYSTEM_ROOT="$HOME/none"
  for source in "$HOME/co" "$HOME/gone"; do DOTFILES_DIR="$source" "$BASH" "$ROOT/plugins/theme/libexec/wallpaper-sync.sh" | grep -o "no wallpaper for [^ ]*"; done'
assert_equals "0|no wallpaper for nowhere-dark
no wallpaper for other-dark" "$RC|$OUT" "and for ~/.dotfiles when that one is gone"

print_summary
