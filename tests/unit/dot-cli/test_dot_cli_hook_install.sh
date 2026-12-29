#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# dot cli hook install / remove (plugins/cli/libexec/hook-install.sh): the
# receiver wired into Claude Code's and Gemini CLI's settings.json and
# Codex's config.toml, in a sandboxed home, through bin/dot. What else is in
# those files stays as it was; a file it cannot read, or a Codex notify of
# someone else's, is left and reported.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-hook-install.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
# The coverage runner's tracing, when it is on: env -i would drop it.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
N=0
JQ_DIR="$(dirname "$(command -v jq)")"

# fresh [AGENT...]: a new home with those agents' config directories and a
# dot on PATH at $B/dot; H is the home.
fresh() {
  local a
  N=$((N + 1))
  H="$WORK/h$N" B="$WORK/b$N"
  mkdir -p "$H" "$B"
  printf '#!/bin/sh\n' >"$B/dot"
  chmod +x "$B/dot"
  for a in "$@"; do mkdir -p "$H/.$a"; done
}

# run ARGS...: `dot cli hook ARGS...` in the home; sets RC and OUT.
run() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$B:$JQ_DIR:/usr/bin:/bin" \
    XDG_STATE_HOME="$H/.state" XDG_CACHE_HOME="$H/.cache" NO_COLOR=1 TERM=dumb \
    bash "$REPO_ROOT/bin/dot" cli hook "$@" 2>&1)" || RC=$?
}

# cmds FILE EVENT: the hook commands for EVENT in a settings.json, one a line.
cmds() { jq -r --arg e "$2" '.hooks[$e][]?.hooks[]?.command' "$1"; }

CLAUDE="'%s/dot' cli hook run --agent claude"

test_start "claude_gets_every_event_and_keeps_the_rest"
fresh claude
S="$H/.claude/settings.json"
printf '{"model":"opus","hooks":{"Stop":[{"hooks":[{"type":"command","command":"say done"}]}]}}\n' >"$S"
chmod 0640 "$S"
run install --agent claude
assert_equals "0" "$RC" "installs"
assert_contains "claude: hook installed in $S" "$OUT" "and says where"
assert_not_contains "trust the changed hooks" "$OUT" "only Codex asks for trust"
want="$(printf "$CLAUDE" "$B")"
for e in SessionStart UserPromptSubmit PreToolUse PostToolUse PermissionRequest Notification Elicitation Stop StopFailure SessionEnd; do
  assert_contains "$want" "$(cmds "$S" "$e")" "$e runs the receiver"
done
assert_equals "opus" "$(jq -r .model "$S")" "other settings stay"
assert_contains "say done" "$(cmds "$S" Stop)" "and so do other hooks"
assert_equals "-rw-r-----" "$(ls -l "$S" | cut -c1-10)" "the file keeps its mode"

test_start "installing_twice_changes_nothing"
before="$(cat "$S")"
run install --agent claude
assert_equals "0|$before" "$RC|$(cat "$S")" "the file is the same"
assert_contains "claude: already installed in $S" "$OUT" "and says so"

test_start "a_moved_dot_replaces_the_old_entry"
mv "$B" "$B.new" && B="$B.new"
run install --agent claude
assert_equals "1" "$(cmds "$S" Stop | grep -c 'cli hook run --agent claude')" "one entry of ours"
assert_contains "$(printf "$CLAUDE" "$B")" "$(cmds "$S" Stop)" "at the new path"

test_start "remove_takes_out_only_ours"
run remove --agent claude
assert_equals "0" "$RC" "removes"
assert_equals "say done" "$(cmds "$S" Stop)" "the other hook stays"
assert_equals '["Stop"]' "$(jq -c '.hooks | keys' "$S")" "and events left empty are gone"
run remove --agent claude
assert_equals "0" "$RC" "a second remove exits 0"
assert_contains "claude: not installed" "$OUT" "having nothing to do"

test_start "remove_drops_an_emptied_hooks_object"
fresh claude
S="$H/.claude/settings.json"
run install --agent claude
run remove --agent claude
assert_equals "null" "$(jq -c .hooks "$S")" "no empty hooks object is left behind"

test_start "a_linked_settings_file_stays_a_link"
fresh claude
mkdir -p "$H/src"
printf '{"model":"opus"}\n' >"$H/src/claude-settings.json"
ln -s ../src/claude-settings.json "$H/.claude/settings.json"
run install --agent claude
assert_true "[[ -L '$H/.claude/settings.json' ]]" "the link is kept"
assert_contains "cli hook run --agent claude" "$(cmds "$H/src/claude-settings.json" Stop)" "and its target gets the hook"

test_start "every_installed_event_is_one_the_receiver_maps"
for a in claude gemini; do
  fresh "$a"
  run install --agent "$a"
  for e in $(jq -r '.hooks | to_entries[] | select(any(.value[].hooks[]; .command | contains(" cli hook run "))) | .key' "$H/.$a/settings.json"); do
    printf '{"session_id":"s-%s","hook_event_name":"%s"}' "$e" "$e" |
      env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="/usr/bin:/bin" XDG_STATE_HOME="$H/.state" \
        bash "$REPO_ROOT/bin/dot" cli hook run --agent "$a" >/dev/null 2>&1
    assert_true "[[ -f '$H/.state/dot/cli/agents/$a/s-$e.json' ]]" "$a $e gives a state"
  done
done

test_start "a_stale_dot_on_path_is_passed_over"
# An older dot first on PATH (a Homebrew install from before `dot cli`)
# answers `Unknown command: cli`: wiring it in breaks every hook event.
fresh claude
S="$H/.claude/settings.json"
printf '#!/bin/sh\necho "Unknown command: $1" >&2\nexit 1\n' >"$B/dot"
run install --agent claude
assert_equals "0" "$RC" "installs"
assert_equals "'$REPO_ROOT/bin/dot' cli hook run --agent claude" "$(cmds "$S" SessionStart)" "with this checkout's dot, not the stale one"

test_start "a_file_that_is_not_json_is_left"
fresh claude
S="$H/.claude/settings.json"
printf '{ not json\n' >"$S"
run install --agent claude
assert_equals "3|{ not json" "$RC|$(cat "$S")" "exit 3, file untouched"
assert_contains "is not valid JSON; left as it was" "$OUT" "and says why"

test_start "json_that_is_not_an_object_is_left"
fresh claude
S="$H/.claude/settings.json"
printf '[]\n' >"$S"
run install --agent claude
assert_equals "3|[]" "$RC|$(cat "$S")" "exit 3, file untouched"
assert_contains "could not edit $S; left as it was" "$OUT" "and says why"

test_start "remove_with_no_settings_file_creates_none"
fresh claude
run remove --agent claude
assert_equals "0|no" "$RC|$([[ -e "$H/.claude/settings.json" ]] && echo yes || echo no)" "nothing to remove, nothing written"
assert_contains "claude: not installed" "$OUT" "and says so"

test_start "a_file_it_cannot_write_is_left"
fresh claude
S="$H/.claude/settings.json"
printf '{}\n' >"$S"
chmod 0500 "$H/.claude"
run install --agent claude
chmod 0700 "$H/.claude"
if [[ "$(id -u)" == 0 ]]; then
  test_skip "running as root, or no PID 1 to see"
else
  assert_equals "3|{}" "$RC|$(cat "$S")" "exit 3, file untouched"
  assert_contains "could not write $S; left as it was" "$OUT" "and says why"
fi

test_start "dry_run_writes_nothing"
fresh claude
run install --agent claude --dry-run
assert_equals "0" "$RC" "a dry run exits 0"
assert_contains "claude: would install the hook in $H/.claude/settings.json" "$OUT" "and says what it would do"
assert_false "[[ -e '$H/.claude/settings.json' ]]" "without writing"

test_start "gemini_gets_its_events_and_a_name"
fresh gemini
S="$H/.gemini/settings.json"
run install --agent gemini
for e in SessionStart BeforeAgent AfterAgent Notification SessionEnd; do
  assert_contains "'$B/dot' cli hook run --agent gemini" "$(cmds "$S" "$e")" "$e runs the receiver"
done
assert_equals "dot-cli-hook" "$(jq -r '.hooks.BeforeAgent[0].hooks[0].name' "$S")" "named, so /hooks can toggle it"
assert_equals "-rw-------" "$(ls -l "$S" | cut -c1-10)" "a new file is private"

test_start "the_receiver_answers_gemini_with_json"
out="$(printf '{"session_id":"g1","hook_event_name":"BeforeAgent"}' |
  env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="/usr/bin:/bin" XDG_STATE_HOME="$H/.state" \
    bash "$REPO_ROOT/bin/dot" cli hook run --agent gemini 2>&1)"
assert_equals "{}" "$out" "Gemini reads stdout as JSON: {} changes nothing"
assert_true "[[ -f '$H/.state/dot/cli/agents/gemini/g1.json' ]]" "and the event is recorded"

test_start "codex_gets_a_top_level_notify"
fresh codex
T="$H/.codex/config.toml"
printf 'model = "o4"\n\n[profiles.fast]\nmodel = "o4-mini"\n' >"$T"
run install --agent codex
assert_equals "0" "$RC" "installs"
assert_equals "notify = [\"$B/dot\", \"cli\", \"hook\", \"run\", \"--agent\", \"codex\"]" "$(head -n 1 "$T")" \
  "notify comes before any table"
assert_contains '[profiles.fast]' "$(cat "$T")" "and the rest stays"
run install --agent codex
assert_equals "1" "$(grep -c '^notify' "$T")" "installing twice keeps one line"
run remove --agent codex
assert_equals "$(printf 'model = "o4"\n\n[profiles.fast]\nmodel = "o4-mini"')" "$(cat "$T")" "remove puts the file back"

test_start "a_notify_of_someone_elses_is_left"
fresh codex
T="$H/.codex/config.toml"
printf 'notify = ["say", "done"]\n' >"$T"
run install --agent codex
assert_equals "3" "$RC" "exit 3"
assert_contains "already has a notify of its own" "$OUT" "and says why"
assert_equals 'notify = ["say", "done"]' "$(cat "$T")" "untouched"
run remove --agent codex
assert_equals "0" "$RC" "remove exits 0"
assert_equals 'notify = ["say", "done"]' "$(cat "$T")" "and leaves it too"

test_start "another_programs_dot_on_path_is_not_wired"
# Graphviz installs a binary named dot; the hook must run ours instead.
fresh codex
printf '\177ELF\002\001\001\000' >"$B/dot"
run install --agent codex
assert_equals "0" "$RC" "installs"
assert_equals "notify = [\"$REPO_ROOT/bin/dot\", \"cli\", \"hook\", \"run\", \"--agent\", \"codex\"]" \
  "$(cat "$H/.codex/config.toml")" "the repo's dot, not the binary on PATH"

test_start "with_no_agent_it_does_the_ones_present"
fresh claude codex
run install
assert_contains "claude: hook installed" "$OUT" "claude, whose directory exists"
assert_contains "codex: hook installed" "$OUT" "codex too"
assert_false "[[ -e '$H/.gemini' ]]" "gemini, absent, is not created"
fresh
run install
assert_contains "No agent configuration found" "$OUT" "nothing present: says so"
assert_equals "0" "$RC" "and that is not an error"

# unwired: what dot doctor and dot system update read; sets RC and OUT
# (stdout only).
unwired() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$B:$JQ_DIR:/usr/bin:/bin" \
    bash "$REPO_ROOT/plugins/cli/libexec/hook-install.sh" unwired "$@" 2>/dev/null)" || RC=$?
}

test_start "unwired_lists_the_agents_an_install_would_change"
fresh claude codex gemini
unwired
assert_equals "0|claude gemini codex" "$RC|$(tr '\n' ' ' <<<"$OUT" | sed 's/ $//')" "all three, before any install"
run install --agent claude
unwired
assert_equals "gemini codex" "$(tr '\n' ' ' <<<"$OUT" | sed 's/ $//')" "claude drops out once wired"
assert_false "[[ -e '$H/.gemini/settings.json' || -e '$H/.codex/config.toml' ]]" "and nothing is written"
fresh
unwired
assert_equals "0|" "$RC|$OUT" "no agent configured: an empty list, not a sentence"

test_start "the_chezmoi_launcher_is_preferred_to_a_versioned_dot"
# mise puts its versioned install first on PATH; wiring that dot breaks
# every hook once mise prunes the version. ~/.local/bin/dot, the launcher
# chezmoi repoints on each apply, outlives the upgrade.
fresh claude
S="$H/.claude/settings.json"
printf '#!/bin/sh\n' >"$B/dot"
mkdir -p "$H/.local/bin"
printf '#!/bin/sh\nexec bash "%s/bin/dot" "$@"\n' "$REPO_ROOT" >"$H/.local/bin/dot"
chmod +x "$H/.local/bin/dot"
run install --agent claude
assert_equals "0" "$RC" "installs"
assert_equals "$(printf "$CLAUDE" "$H/.local/bin")" "$(cmds "$S" SessionStart)" "with the launcher, not the dot first on PATH"
unwired
assert_equals "0|" "$RC|$OUT" "and unwired agrees it is wired"

test_start "a_broken_launcher_is_passed_over"
fresh claude
S="$H/.claude/settings.json"
mkdir -p "$H/.local/bin"
printf '#!/bin/sh\nexit 1\n' >"$H/.local/bin/dot"
chmod +x "$H/.local/bin/dot"
run install --agent claude
assert_equals "$(printf "$CLAUDE" "$B")" "$(cmds "$S" SessionStart)" "the dot on PATH, not a launcher that fails"

# run_hook_install MODE...: hook-install.sh MODE itself, as dot doctor and the apply
# step call it; sets RC and OUT.
run_hook_install() {
  RC=0
  OUT="$(env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$B:$JQ_DIR:/usr/bin:/bin" \
    bash "$REPO_ROOT/plugins/cli/libexec/hook-install.sh" "$@" 2>&1)" || RC=$?
}
# launcher: the ~/.local/bin/dot that chezmoi writes.
launcher() {
  mkdir -p "${H:?}/.local/bin"
  printf '#!/bin/sh\nexec bash "%s/bin/dot" "$@"\n' "$REPO_ROOT" >"${H:?}/.local/bin/dot"
  chmod +x "${H:?}/.local/bin/dot"
}
# point FILE DOT: FILE, wired to the launcher, now calls DOT.
point() {
  local text
  text="$(sed "s|$H/.local/bin/dot|$2|g" "$1")"
  printf '%s\n' "$text" >"$1"
}
# wired_to DOT: the three agents hooked to DOT, as an older install left them.
wired_to() {
  launcher
  run install
  local f
  for f in .claude/settings.json .gemini/settings.json .codex/hooks.json .codex/config.toml; do point "$H/$f" "$1"; done
}
OLD=.local/share/mise/installs/github-sebastienrousseau-dotfiles/0.2.570/bin/dot

test_start "broken_lists_the_agents_whose_dot_is_gone"
fresh claude codex gemini
run_hook_install broken
assert_equals "0|" "$RC|$OUT" "agents that were never hooked are not broken"
wired_to "$H/$OLD"
run_hook_install broken
assert_equals "0|claude gemini codex" "$RC|$(tr '\n' ' ' <<<"$OUT" | sed 's/ $//')" "all three call a dot that is gone"
mkdir -p "$H/${OLD%/*}" && cp "$H/.local/bin/dot" "$H/$OLD"
run_hook_install broken
assert_equals "0|" "$RC|$OUT" "none while that version is still installed"

test_start "repair_points_old_hooks_at_the_launcher"
# mise prunes a version after the update, so its path is replaced while it
# still works.
run_hook_install repair
assert_equals "0" "$RC" "repairs"
assert_equals "0" "$(cat "$H/.claude/settings.json" "$H/.gemini/settings.json" "$H/.codex/hooks.json" "$H/.codex/config.toml" | grep -c 0.2.570)" "no agent keeps the versioned path"
assert_equals "$(printf "$CLAUDE" "$H/.local/bin")" "$(cmds "$H/.claude/settings.json" SessionStart)" "claude calls the launcher"
assert_contains "trust the changed hooks" "$OUT" "Codex has to be told to trust the changed hook"
run_hook_install unwired
assert_equals "0|" "$RC|$OUT" "nothing is left to install"
run_hook_install repair
assert_equals "0|" "$RC|$OUT" "a second repair has nothing to do or say"

test_start "repair_adds_no_hook_nobody_asked_for"
fresh claude codex gemini
launcher
printf '{"model":"x"}\n' >"$H/.claude/settings.json"
run_hook_install repair
assert_equals "0|" "$RC|$OUT" "agents without our hooks are left alone"
assert_equals '{"model":"x"}' "$(cat "$H/.claude/settings.json")" "their settings are not rewritten"
assert_false "[[ -e '$H/.gemini/settings.json' || -e '$H/.codex/config.toml' || -e '$H/.codex/hooks.json' ]]" "and none are created"

test_start "repair_keeps_a_dot_someone_chose"
fresh claude
launcher
mkdir -p "$H/src/bin" && cp "$H/.local/bin/dot" "$H/src/bin/dot"
run install --agent claude
point "$H/.claude/settings.json" "$H/src/bin/dot"
run_hook_install repair
assert_equals "0|" "$RC|$OUT" "a checkout's dot that works is kept"
assert_equals "$(printf "$CLAUDE" "$H/src/bin")" "$(cmds "$H/.claude/settings.json" SessionStart)" "as it was"

test_start "repair_keeps_the_events_someone_took_out"
fresh claude
launcher
jq -n --arg c "'$H/$OLD' cli hook check --agent claude" '{hooks: {PreToolUse: [{hooks: [{type: "command", command: $c}, {type: "command", command: "other"}]}]}}' >"$H/.claude/settings.json"
run_hook_install repair
assert_equals "PreToolUse" "$(jq -r '.hooks | keys | join(" ")' "$H/.claude/settings.json")" "only the path changes"
assert_equals "'$H/.local/bin/dot' cli hook check --agent claude|other" "$(cmds "$H/.claude/settings.json" PreToolUse | paste -sd'|' -)" "and other hooks stay"

test_start "bad_usage_exits_1"
fresh claude
run install --agent vim
assert_equals "1" "$RC" "an unknown agent"
assert_contains "--agent takes claude, gemini or codex" "$OUT" "is named"
run install --bogus
assert_equals "64" "$RC" "an unknown option too"
run install claude
assert_equals "1" "$RC" "an agent named without --agent"
assert_contains "unknown option claude" "$OUT" "is named as well"

test_start "a_file_that_cannot_be_written_is_reported"
fresh claude
rm -rf "${H:?}/.claude"
echo "not a folder" >"$H/.claude"
run install --agent claude
assert_equals "3" "$RC" "no folder for it: exit 3"
assert_contains "could not write $H/.claude/settings.json" "$OUT" "and the file is named"
fresh claude
printf '#!/bin/sh\nexit 1\n' >"$B/mv"
chmod +x "$B/mv"
run install --agent claude
rm -f "${B:?}/mv"
assert_equals "3" "$RC" "it cannot be put in place: exit 3"
assert_contains "could not write $H/.claude/settings.json" "$OUT" "and the file is named"
assert_equals "" "$(ls -A "$H/.claude")" "and nothing is left beside it"
run install --agent xclaude
assert_equals "1" "$RC" "an agent that only ends like one"

test_start "a_link_loop_ends"
fresh claude
ln -s settings.json "$H/.claude/settings.json"
RC=0
run_with_timeout 20 env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$H" PATH="$B:$JQ_DIR:/usr/bin:/bin" \
  XDG_STATE_HOME="$H/.state" bash "$REPO_ROOT/bin/dot" cli hook install --agent claude >/dev/null 2>&1 || RC=$?
assert_not_equals "124" "$RC" "following links stops instead of hanging"

echo ""
print_summary
[[ "$TESTS_FAILED" -eq 0 ]]
