#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# What only the maintainer wants on a computer is not installed for others.
#
# Every install wrote the maintainer's own rules for AI agents, which let an
# agent merge pull requests and sign commits, into the home of whoever
# installed dot, and every Mac copied the maintainer's repositories each night.
# Covers the features.maintainer flag, .chezmoiignore.tmpl, the corralctl
# launch agent and run_onchange_after_36-maintainer.sh.tmpl.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  echo "SKIP: chezmoi renders the templates"
  echo "RESULTS:0:0:0"
  exit 0
fi

W="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/dot-maintainer.XXXXXX")" && pwd)"
trap 'rm -rf "${W:?}"' EXIT
H="$W/home"
mkdir -p "$H" "$W/stand-ins"

# cz <system> <flags> <args...>: chezmoi for a computer with that system and
# with those features on. It only reads.
cz() {
  local f
  printf '[data.features]\n' >"$W/settings.toml"
  for f in $2; do printf '%s = true\n' "$f" >>"$W/settings.toml"; done
  env -i HOME="$H" PATH="$PATH" chezmoi --source "$REPO_ROOT/defaults" --config "$W/settings.toml" --destination "$H" \
    --persistent-state "$W/state.boltdb" --override-data "{\"chezmoi\":{\"os\":\"$1\"}}" "${@:3}"
}
managed() { cz "$1" "$2" managed --include files --exclude externals --path-style "${3:-relative}" 2>"$W/err"; }
personal='^(Code/|\.claude/CLAUDE\.md$|\.codex/AGENTS\.md$|\.perplexity/|\.config/mise/conf\.d/22-standards|\.config/zsh/rc\.d/45-standards|\.local/bin/corralctl-|\.config/systemd/user/corralctl)'

for system in linux darwin; do
  test_start "others_get_nothing_personal_on_$system"
  managed "$system" "" >"$W/files"
  assert_true "[[ $(wc -l <"$W/files") -gt 300 ]]" "the list of installed files is there"
  assert_equals "" "$(grep -E "$personal" "$W/files")" "no rules, standards or jobs of the maintainer"

  test_start "the_maintainer_gets_all_of_it_on_$system"
  managed "$system" maintainer >"$W/files"
  assert_equals ".claude/CLAUDE.md .codex/AGENTS.md .config/mise/conf.d/22-standards.toml .config/zsh/rc.d/45-standards.zsh .local/bin/corralctl-sync.sh .perplexity/AGENTS.md Code/AGENTS.md" \
    "$(grep -xE '\.claude/CLAUDE\.md|\.codex/AGENTS\.md|\.config/(mise|zsh).*standards.*|\.local/bin/corralctl-sync\.sh|\.perplexity/.*|Code/AGENTS\.md' "$W/files" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" \
    "each file is installed"
done

test_start "no_installed_file_speaks_for_the_maintainer"
# A new file of this kind fails here, whatever it is called.
managed darwin "" source-absolute >"$W/files"
assert_equals "" "$(tr '\n' '\0' <"$W/files" | xargs -0 grep -lE 'my standing instruction|It is my standard|^OWNER="?(\$\{[A-Z_]*:-)?sebastienrousseau|/(Users|home)/seb/' 2>/dev/null)" \
  "no file gives an agent the maintainer's word, or works on their repositories"

test_start "gemini_gets_no_link_to_the_maintainers_rules"
link="$REPO_ROOT/defaults/run_onchange_after_35-link-standards.sh.tmpl"
assert_equals "0 1" "$(cz linux "" execute-template <"$link" | grep -c '^bash ') $(cz linux maintainer execute-template <"$link" | grep -c '^bash ')" \
  "the link is made for the maintainer only"

agent="defaults/private_Library/LaunchAgents/com.sebastienrousseau.corralctl.plist.tmpl"
test_start "the_nightly_job_is_the_maintainers"
assert_equals "" "$(cz darwin "" execute-template <"$REPO_ROOT/$agent")" "empty for others, so that chezmoi removes the file"
assert_equals "<?xml" "$(cz darwin maintainer execute-template <"$REPO_ROOT/$agent" | head -c 5)" "a property list for the maintainer"

# The script, run with stand-ins for macOS's own programs.
# launchctl lets go of the job at the first bootout; with REFUSES it never loads one.
cat >"$W/stand-ins/launchctl" <<EOF
#!/bin/sh
[ "\$1" = print ] && exit 113
echo "\$*" >>"$W/calls"
[ "\$1" != bootstrap ] || [ -z "\$REFUSES" ] || { echo "Bootstrap failed: 5: Input/output error" >&2; exit 5; }
EOF
printf '#!/bin/sh\necho "NFSHomeDirectory: %s"\n' "$H" >"$W/stand-ins/dscl"
chmod +x "${W:?}/stand-ins/launchctl" "${W:?}/stand-ins/dscl"
# apply <system> <flags>: sets RC, OUT and CALLS.
apply() {
  : >"$W/calls"
  cz "$1" "$2" execute-template <"$REPO_ROOT/defaults/run_onchange_after_36-maintainer.sh.tmpl" >"$W/script"
  RC=0
  OUT="$(env -i HOME="$H" REFUSES="${REFUSES:-}" DOT_LAUNCHD_INTERVAL=0 PATH="$W/stand-ins:$PATH" bash "$W/script" 2>&1 </dev/null)" || RC=$?
  CALLS="$(sed "s/$(id -u)/ID/g; s#$H#HOME#" "$W/calls")"
}

test_start "an_upgraded_mac_stops_the_job_and_names_what_was_left"
mkdir -p "$H/.claude" "$H/.codex" "$H/Code" "$H/.local/bin" "$H/.config/zsh/rc.d"
cp "$REPO_ROOT/defaults/dot_claude/CLAUDE.md" "$H/.claude/CLAUDE.md"
echo "my own notes" >"$H/.codex/AGENTS.md"
cp "$REPO_ROOT/defaults/Code/AGENTS.md" "$H/Code/AGENTS.md"
mkdir -p "$H/.gemini"
cp "$REPO_ROOT/defaults/Code/GEMINI.md" "$H/Code/GEMINI.md"
ln -s "$H/Code/GEMINI.md" "$H/.gemini/GEMINI.md"
cp "$REPO_ROOT/defaults/dot_local/bin/executable_corralctl-sync.sh" "$H/.local/bin/corralctl-sync.sh"
cp "$REPO_ROOT/defaults/dot_config/zsh/rc.d/45-standards.zsh" "$H/.config/zsh/rc.d/45-standards.zsh"
apply darwin ""
assert_equals "0|bootout gui/ID/com.sebastienrousseau.corralctl" "$RC|$CALLS" "the job is stopped, and not started again"
assert_contains "~/.claude/CLAUDE.md"$'\n'"  ~/.gemini/GEMINI.md"$'\n'"  ~/Code/AGENTS.md"$'\n'"  ~/Code/GEMINI.md"$'\n' "$OUT" "the maintainer's files are named"
assert_equals "no" "$([[ "$OUT" == *.codex* ]] && echo yes || echo no)" "a file of the user's own is not"
assert_true "[[ -f '$H/.claude/CLAUDE.md' && -f '$H/Code/AGENTS.md' ]]" "nothing of the user's is deleted"
assert_true "[[ ! -e '$H/.local/bin/corralctl-sync.sh' && ! -e '$H/.config/zsh/rc.d/45-standards.zsh' ]]" "the job's script and the daily check are gone"
echo "# mine" | tee "$H/.local/bin/corralctl-sync.sh" >"$H/.config/zsh/rc.d/45-standards.zsh"
apply darwin ""
assert_equals "0 2" "$RC $(cat "$H/.local/bin/corralctl-sync.sh" "$H/.config/zsh/rc.d/45-standards.zsh" | grep -c '^# mine$')" "but not one that was changed"
rm "$H/.local/bin/corralctl-sync.sh" "$H/.config/zsh/rc.d/45-standards.zsh"

test_start "a_new_computer_hears_nothing"
rm -rf "${H:?}/.claude" "${H:?}/Code" "${H:?}/.gemini"
apply linux ""
assert_equals "0||" "$RC|$CALLS|$OUT" "no message, no job"

test_start "the_maintainers_mac_loads_the_job"
apply darwin maintainer
assert_equals "0|bootout gui/ID/com.sebastienrousseau.corralctl bootstrap gui/ID HOME/Library/LaunchAgents/com.sebastienrousseau.corralctl.plist|" \
  "$RC|$(tr '\n' ' ' <<<"$CALLS" | sed 's/ $//')|$OUT" "stopped, then started with today's text"

test_start "a_job_that_launchd_refuses_is_tried_again_and_reported"
REFUSES=1 apply darwin maintainer
assert_equals "0 5" "$RC $(grep -c '^bootstrap' <<<"$CALLS")" "asked five times, and the apply goes on"
assert_contains "com.sebastienrousseau.corralctl is not running: launchd refused it (Bootstrap failed: 5: Input/output error)" "$OUT" "what happened"
assert_contains "To start it now: launchctl bootstrap" "$OUT" "and what to run"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
