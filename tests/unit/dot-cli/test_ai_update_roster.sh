#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# `dot ai update` (plugins/ai/libexec/ai/ai-update.sh) updates each roster
# tool by the route that installs it. A mise tool's pin moves to its newest
# gated release in [ai_tools] and conf.d together, in a real git checkout,
# conf.d is deployed, then `mise install` (never `mise use -g`) installs it;
# a native tool reruns its installer. mise, chezmoi and curl are stubs that
# record their calls; the pin files are copies of the repository's own.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/ai-update.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
CALLS="$WORK/calls"
CHECKOUT="$WORK/checkout"
DATA="defaults/.chezmoidata.toml"
CONF="defaults/dot_config/mise/conf.d/00-dotfiles.toml"
DEPLOYED="$WORK/home/.config/mise/conf.d/00-dotfiles.toml"
mkdir -p "$WORK/bin" "$CHECKOUT/$(dirname "$CONF")" "$(dirname "$DEPLOYED")"

cat >"$WORK/bin/mise" <<'STUB'
#!/usr/bin/env bash
echo "mise $*" >>"$CALLS"
if [[ "$1 $2" == "tool --backend" ]]; then
  case "$3" in codex) echo aqua:openai/codex ;; esac
fi
if [[ "$1" == latest ]]; then
  case "$2" in
    aqua:openai/codex@0) echo 0.999.0 ;;
    pipx:aider-chat@0) echo 0.99.1 ;;
    *) echo "${MISE_SAME:-}" ;;
  esac
fi
exit 0
STUB
cat >"$WORK/bin/chezmoi" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  source-path) printf '%s\n' "$STUB_SOURCE" ;;
  execute-template) exit 1 ;;
  apply)
    echo "chezmoi $*" >>"$CALLS"
    cp "$CHECKOUT/defaults/dot_config/mise/conf.d/00-dotfiles.toml" "$DEPLOYED"
    ;;
esac
STUB
printf '#!/bin/sh\nexit 0\n' >"$WORK/bin/curl"
chmod +x "$WORK/bin/mise" "$WORK/bin/chezmoi" "$WORK/bin/curl"

# reset: a fresh checkout and deployed conf.d from the repository's pins.
reset() {
  rm -rf "$CHECKOUT/.git" "$WORK/home/.config/mise/config.toml"
  cp "$REPO_ROOT/$DATA" "$CHECKOUT/$DATA"
  cp "$REPO_ROOT/$CONF" "$CHECKOUT/$CONF"
  cp "$REPO_ROOT/$CONF" "$DEPLOYED"
  git -C "$CHECKOUT" init -q
  git -C "$CHECKOUT" add defaults
  git -C "$CHECKOUT" -c user.name=T -c user.email=t@example.invalid -c commit.gpgsign=false \
    -c core.hooksPath=/dev/null commit -q -m pins
}

# lib <snippet> [VAR=value...]: run <snippet> with the AI libraries loaded;
# prints its output, then rc=<status>.
lib() {
  local snippet="$1" rc=0 out
  shift
  : >"$CALLS"
  # The coverage harness's hooks pass through env -i, as in the alias tests.
  out="$(env -i HOME="$WORK/home" PATH="$WORK/bin:/usr/bin:/bin" NO_COLOR=1 CALLS="$CALLS" \
    ${BASH_ENV:+BASH_ENV="$BASH_ENV"} ${PS4:+PS4="$PS4"} \
    ${COV_TRACE_FILE:+COV_TRACE_FILE="$COV_TRACE_FILE"} ${COV_ROOT:+COV_ROOT="$COV_ROOT"} \
    CHECKOUT="$CHECKOUT" DEPLOYED="$DEPLOYED" STUB_SOURCE="$CHECKOUT/defaults" "$@" \
    bash -c 'source "$1/lib/dot/ui.sh"; source "$1/lib/dot/utils.sh"
      source "$1/plugins/ai/libexec/ai/ai-provision.sh"
      _AI_PINS_FILE="$2/defaults/.chezmoidata.toml"
      '"$snippet" _ "$REPO_ROOT" "$CHECKOUT" 2>&1)" || rc=$?
  printf '%s\nrc=%s\n' "$out" "$rc"
}
# pin_in <file> <[table]> <key>: the key's line in that table of the checkout.
pin_in() {
  awk -v t="$2" -v k="$3" '/^\[/ { on = ($0 == t); next }
    on { key = $1; gsub(/"/, "", key); if (key == k && $2 == "=") { print; exit } }' "$CHECKOUT/$1"
}
pin_of() { awk -F '"' -v k="$1" '$2 == k || $1 == k " = " { print $0; exit }' "$REPO_ROOT/$DATA" | sed -E 's/.*= "([^"]*)".*/\1/'; }

test_start "every_roster_tool_has_an_install_and_update_route"
routes="$(lib 'for b in "${AI_ROSTER_BINS[@]}" "${AI_ROSTER_ECO_BINS[@]}"; do
  ai_install_method "$b" >/dev/null || echo "no route: $b"; done')"
assert_not_contains "no route" "$routes" "dot ai can install, and so update, every tool the roster lists"
assert_contains "rc=0" "$routes" "the check ran"

test_start "a_newer_release_moves_both_pins_and_installs_it"
reset
out="$(lib 'ai_update_tool codex')"
assert_contains "rc=0" "$out" "codex updates"
assert_equals '"codex" = "0.999.0"' "$(pin_in "$DATA" "[ai_tools]" codex)" "[ai_tools] moves"
assert_equals 'codex = "0.999.0"' "$(pin_in "$CONF" "[tools]" codex)" "conf.d moves with it"
assert_contains "chezmoi apply --force --no-tty $WORK/home/.config/mise/conf.d/00-dotfiles.toml" \
  "$(cat "$CALLS")" "conf.d is deployed from the checkout"
assert_contains "mise install codex@0.999.0" "$(cat "$CALLS")" "then mise installs the new pin"
assert_not_contains "mise use" "$(cat "$CALLS")" "never mise use -g, which would pin it in config.toml"
assert_contains "codex $(pin_of codex) -> 0.999.0" "$out" "the move is reported"

test_start "an_inline_table_pin_keeps_its_options"
reset
lib 'ai_update_tool aider' >/dev/null
assert_equals '"pipx:aider-chat" = { version = "0.99.1", uvx_args = "--python 3.12" }' \
  "$(pin_in "$CONF" "[tools]" pipx:aider-chat)" "only the version changes"
assert_equals '"pipx:aider-chat" = "0.99.1"' "$(pin_in "$DATA" "[ai_tools]" pipx:aider-chat)" "and [ai_tools] follows"
assert_contains 'mise install pipx:aider-chat[uvx_args=--python 3.12]@0.99.1' "$(cat "$CALLS")" \
  "installed with its options"

test_start "a_current_pin_is_installed_unchanged"
reset
out="$(lib 'ai_update_tool copilot')"
assert_contains "rc=0" "$out" "copilot is up to date"
assert_equals "" "$(git -C "$CHECKOUT" status --porcelain -- defaults)" "no pin file changes"
assert_contains "mise install npm:@github/copilot@$(pin_of npm:@github/copilot)" "$(cat "$CALLS")" \
  "the pinned release is installed"
assert_not_contains "chezmoi apply" "$(cat "$CALLS")" "nothing to deploy"

# As for everybody who installed the dotfiles with mise: `dot ai update` said
# "up to date" there while a newer release was out.
bare() { lib "$1" STUB_SOURCE="$WORK/not-a-checkout/defaults" DOTFILES_DEV_DIR="$WORK/none" "${@:2}"; }
OWN="$WORK/home/.config/mise/config.toml" NOTES="$WORK/home/.local/state/dot/ai/own-pins"
test_start "without_a_checkout_the_newest_release_is_your_own_pin"
reset
rm -rf "${CHECKOUT:?}/.git"
out="$(bare 'ai_update_tool codex; rc=$?; ai_update_report codex "$rc"; exit "$rc"')"
assert_contains "rc=0" "$out" "the update succeeds"
assert_contains "updated: $(pin_of codex) -> 0.999.0" "$out" "and says from what to what"
assert_contains "mise use -g codex@0.999.0" "$(cat "$CALLS")" "mise uses the new release"
assert_equals "\"codex\" = \"$(pin_of codex)\"" "$(pin_in "$DATA" "[ai_tools]" codex)" "the dotfiles are not touched"
assert_equals "codex" "$(cat "$NOTES")" "dot notes that the pin is its own"
printf '[tools]\ncodex = "0.999.0"\n' >"$OWN"
out="$(bare 'ai_update_tool codex; ai_update_report codex $?')"
assert_contains "up to date (0.999.0)" "$out" "the next update has nothing to do"
assert_not_contains "unuse" "$(cat "$CALLS")" "and does not take it back"
assert_equals "codex" "$(cat "$NOTES")" "noted once"

test_start "what_is_not_known_is_not_called_up_to_date"
reset
out="$(bare 'ai_update_tool copilot; ai_update_report copilot $?')"
assert_contains "mise did not say which release is the newest" "$out" "no answer, as without a network"
assert_not_contains "up to date" "$out" "is no good news"

test_start "what_mise_says_is_shown_only_when_it_fails"
reset
NOISY='mise() { echo "downloading artifact for lock-time provenance verification" >&2; [[ "$1" != use ]] || return "$BAD"; [[ "$1" != latest ]] || echo 0.999.0; }; '
out="$(bare "$NOISY"'ai_update_tool codex >"$HOME/said" 2>&1; rc=$?; cat "$HOME/said"; exit "$rc"' BAD=0)"
assert_contains "rc=0" "$out" "it is installed"
assert_not_contains "provenance" "$out" "and mise's own words stay away"
out="$(bare "$NOISY"'ai_update_tool codex' BAD=1)"
assert_contains "rc=1" "$out" "a failed install is one"
assert_contains "provenance" "$out" "and shows what mise said"
rm -f "$NOTES"

test_start "a_global_pin_that_outranks_conf_d_is_removed"
reset
printf '[tools]\n"aqua:charmbracelet/crush" = "0.101.0"\n' >"$WORK/home/.config/mise/config.toml"
out="$(lib 'ai_update_tool crush')"
assert_contains "mise unuse -g --no-prune aqua:charmbracelet/crush" "$(cat "$CALLS")" \
  "the mise use -g pin is removed, the install kept"
assert_contains "mise install aqua:charmbracelet/crush@" "$(cat "$CALLS")" "then conf.d's pin is installed"

test_start "a_native_tool_reruns_its_installer"
reset
out="$(lib 'install_amp_native() { echo "native amp" >>"$CALLS"; mkdir -p "$HOME/.local/bin"; : >"$HOME/.local/bin/amp"; chmod +x "$HOME/.local/bin/amp"; }
  ai_update_tool amp')"
assert_contains "rc=0" "$out" "amp updates"
assert_equals "native amp" "$(cat "$CALLS")" "through the installer dot ai install runs"

test_start "a_latest_equal_to_the_pin_moves_nothing"
reset
out="$(lib 'ai_update_tool copilot' MISE_SAME="$(pin_of npm:@github/copilot)")"
assert_contains "rc=0" "$out" "copilot is up to date"
assert_not_contains "chezmoi apply" "$(cat "$CALLS")" "an equal release is not a move"
assert_not_contains " -> " "$out" "and none is reported"

test_start "a_failed_deploy_fails_the_update"
reset
cat >"$WORK/bin/chezmoi-fail" <<'STUB'
#!/usr/bin/env bash
case "$1" in source-path) printf '%s\n' "$STUB_SOURCE" ;; apply) exit 1 ;; *) exit 1 ;; esac
STUB
chmod +x "$WORK/bin/chezmoi-fail"
out="$(lib 'chezmoi() { "$CHEZMOI_STUB" "$@"; }; ai_update_tool codex' CHEZMOI_STUB="$WORK/bin/chezmoi-fail")"
assert_contains "rc=1" "$out" "codex is not updated when conf.d cannot be deployed"
assert_not_contains "mise install" "$(cat "$CALLS")" "and nothing is installed"
assert_not_contains " -> " "$out" "nor a move reported"

test_start "a_package_without_a_pin_fails"
out="$(lib '_ai_update_mise npm:not-pinned')"
assert_contains "rc=1" "$out" "an unpinned package is not updated"
assert_contains "no pinned version in [ai_tools]" "$out" "and says why"

test_start "pin_rewrite_leaves_the_file_when_it_cannot"
printf '[tools]\nother = "1"\n' >"$WORK/pins.toml"
out="$(lib "_ai_pin_rewrite '$WORK/pins.toml' '[tools]' codex 2.0.0")"
assert_contains "rc=1" "$out" "a key that is not there is a failure"
assert_equals "$(printf '[tools]\nother = "1"')" "$(cat "$WORK/pins.toml")" "and the file is untouched"
assert_equals "" "$(find "$WORK" -maxdepth 1 -name 'pins.toml.*')" "with no temp file left"
mkdir -p "$WORK/ro" && printf '[tools]\ncodex = "1"\n' >"$WORK/ro/pins.toml" && chmod 555 "$WORK/ro"
out="$(lib "_ai_pin_rewrite '$WORK/ro/pins.toml' '[tools]' codex 2.0.0")"
chmod 755 "$WORK/ro"
assert_contains "rc=1" "$out" "an unwritable directory is a failure"
assert_equals 'codex = "1"' "$(sed -n 2p "$WORK/ro/pins.toml")" "and the pin is unchanged"

test_start "a_missing_prerequisite_skips_the_tool"
out="$(lib 'PATH="$HOME/nowhere"; ai_update_tool codex')"
assert_contains "rc=2" "$out" "no mise: codex is skipped, not failed"
out="$(lib 'install_amp_native() { echo ran >>"$CALLS"; }; PATH="$HOME/nowhere"; ai_update_tool amp')"
assert_contains "rc=2" "$out" "no curl: amp is skipped"
assert_equals "" "$(cat "$CALLS")" "and its installer is not run"

test_start "update_targets_installed_tools_by_name"
out="$(lib 'ai_update_todo nope')"
assert_contains "not a roster tool" "$out" "an unknown name is refused"
assert_contains "rc=1" "$out" "with a failure"
out="$(lib 'ai_update_todo codex')"
assert_contains "not installed — dot ai install codex" "$out" "a missing tool points at install"
assert_contains "rc=1" "$out" "with a failure"
INSTALL_CORRAL='mkdir -p "$HOME/.local/bin"; printf "#!/bin/sh\n" >"$HOME/.local/bin/corralctl"; chmod +x "$HOME/.local/bin/corralctl"'
out="$(lib "$INSTALL_CORRAL"'; todo=(); ai_update_todo corralctl; echo "rc1=$? todo=${todo[*]}"')"
assert_contains "rc1=0 todo=corralctl" "$out" "an installed tool is the whole todo"
out="$(lib "$INSTALL_CORRAL"'; todo=(); ai_update_todo all; echo "todo=${todo[*]}"')"
assert_contains "corralctl" "$out" "suite tools are updated too, not only agents"
out="$(lib 'rm -rf "$HOME/.local/bin"; todo=(); ai_update_todo all')"
assert_contains "nothing installed to update" "$out" "an empty roster says so"
assert_contains "rc=0" "$out" "and having nothing to do is no failure"

test_start "a_program_that_a_cleaner_removed_is_named_and_repaired"
DEAD='mkdir -p "$HOME/.local/bin"; ln -sfn "$HOME/gone/2.1.358" "$HOME/.local/bin/claude"; '
assert_contains "its program is gone" "$(lib "$DEAD"'ai_why_missing claude cl')" "a dead link is no missing tool"
assert_contains "dot ai install cl" "$(lib "$DEAD"'ai_why_missing claude cl')" "and the repair is one command"
assert_contains "not installed: dot ai install codex" "$(lib "$DEAD"'ai_why_missing codex codex')" "one that was never here"
BUNDLE="${DEAD/gone\/2.1.358/.local/share/claude/versions/bundles/2.1.358/claude}"
assert_contains "its program is gone" "$(lib "$BUNDLE"'ai_why_missing claude claude')" "nor one into the folder of bundles"
# As the installer of Claude Code: it cannot write through a link to nothing.
VENDOR='install_claude_native() { [[ ! -L "$HOME/.local/bin/claude" ]] || return 1
  printf "#!/bin/sh\n" >"$HOME/.local/bin/claude"; chmod +x "$HOME/.local/bin/claude"; }; '
out="$(lib "$DEAD$VENDOR"'ai_install_tool claude')"
assert_contains "rc=0" "$out" "the dead link is out of the way of the installer"
out="$(lib "$DEAD$VENDOR"'echo mine >"$HOME/real"; ln -sfn "$HOME/real" "$HOME/.local/bin/codex"; _ai_drop_dead_link codex; cat "$HOME/.local/bin/codex"')"
assert_contains "mine" "$out" "a link that leads somewhere stays"

test_start "update_each_reports_and_counts_failures"
CMDS='source "$1/plugins/ai/libexec/ai/ai-commands.sh"; '
out="$(lib "$CMDS"'ai_update_tool() { [[ "$1" != bad ]]; }; _ai_update_each good')"
assert_contains "rc=0" "$out" "all updated is success"
out="$(lib "$CMDS"'ai_update_tool() { [[ "$1" != bad ]]; }; _ai_update_each good bad')"
assert_contains "bad" "$(printf '%s\n' "$out" | grep 'update failed')" "the failed tool is reported"
assert_contains "1 tool(s) not updated" "$out" "and counted"
assert_contains "rc=1" "$out" "so the update fails"

test_start "update_by_name_updates_that_tool"
reset
out="$(lib "$CMDS$INSTALL_CORRAL"'; ai_prepare() { :; }; _ai_update corralctl')"
assert_contains "mise install" "$(cat "$CALLS")" "dot ai update corralctl installs its pin"
assert_contains "rc=0" "$out" "and succeeds"

test_start "a_dangling_native_symlink_is_repaired_by_update"
DANGLING_CLAUDE='rm -rf "$HOME/.local/bin"; mkdir -p "$HOME/.local/bin"
  ln -s "$HOME/.local/share/claude/versions/missing" "$HOME/.local/bin/claude"'
out="$(lib "$DANGLING_CLAUDE"'; p=0; _ai_tool_present claude || p=$?; echo "present=$p"
  todo=(); n=0; ai_update_todo claude || n=$?; echo "named=$n:${todo[@]+"${todo[*]}"}"
  todo=(); a=0; ai_update_todo all || a=$?; echo "all=$a:${todo[@]+"${todo[*]}"}"')"
assert_contains "present=1" "$out" "a dangling symlink is not counted as a working binary"
assert_contains "named=0:claude" "$out" "dot ai update claude targets the dangling install"
assert_contains "all=0:claude" "$out" "dot ai update includes the dangling install"
out="$(lib "$DANGLING_CLAUDE"'; install_claude_native() { echo "unfixed" >>"$CALLS"; }; ai_update_tool claude')"
assert_contains "rc=1" "$out" "an installer that leaves the link dangling fails the update"
out="$(lib "$DANGLING_CLAUDE"'; install_claude_native() {
  echo "repaired" >>"$CALLS"; rm -f "$HOME/.local/bin/claude"
  printf "#!/bin/sh\n" >"$HOME/.local/bin/claude"; chmod +x "$HOME/.local/bin/claude"; }
  ai_update_tool claude')"
assert_contains "rc=0" "$out" "replacing the dangling symlink with an executable succeeds"
assert_equals "repaired" "$(cat "$CALLS")" "through the native installer"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
