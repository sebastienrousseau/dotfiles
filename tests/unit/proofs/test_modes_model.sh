#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2154
# proofs/Dotfiles/Modes.lean says under which profile dot agent starts a
# command and what dot agent mode set keeps; Context.lean what other agents
# get of CLAUDE.md, and where a skill is copied. Here the shipped functions
# answer the same questions, on a profiles file of this test's own.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-modes.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1
export AGENT_PROFILE_CONFIG="$WORK/profiles.json" AGENT_STATE_FILE="$WORK/mode.env"
unset CLAUDE_CONFIG_DIR DOT_AGENT_PROFILE DOT_AGENT_SANDBOX

# "gone" is no profile, so "dot agent mode run gone" runs a command. There is
# no chezmoi here: agents.sh then takes the repository it stands in.
STUBS="$WORK/stubs"
mkdir -p "$HOME" "$STUBS"
printf '#!/bin/sh\necho "ran under $DOT_AGENT_PROFILE"\n' >"$STUBS/probe"
printf '#!/bin/sh\nexit 1\n' >"$STUBS/chezmoi"
cp "$STUBS/probe" "$STUBS/gone"
chmod +x "${STUBS:?}/probe" "${STUBS:?}/gone" "${STUBS:?}/chezmoi"
PATH="$STUBS:$PATH"

source "$REPO_ROOT/lib/dot/sdk.sh"
source "$REPO_ROOT/lib/dot/log.sh"
source "$REPO_ROOT/plugins/agent/libexec/agent.sh"
set +e
dot_sandbox_prepare() { DOT_SANDBOX=(); }

# profiles STRICT DELEGATION: the file that ModesVectors.config is.
profiles() {
  jq -n --arg strict "$1" --arg on "$2" '
    def limits($c; $a; $f; $n; $s): {canDelegate: $c, approval: $a, filesystem: $f, network: $n, mcpProfile: "strict", maxSteps: $s};
    {defaultProfile: "ask",
     profiles: {ask: limits(false; "manual"; "read-only"; "off"; 1), apply: limits(true; "on-request"; "workspace-write"; "on"; 6),
       audit: limits(true; "manual"; "read-only"; "off"; 8)},
     rbac: {enforcement: (if $strict == "yes" then "strict" else "advisory" end), defaultRole: "developer",
       roles: {viewer: {allowedProfiles: ["ask"]}, developer: {allowedProfiles: ["ask", "apply"]},
         admin: {allowedProfiles: ["ask", "apply", "audit", "gone"]}}},
     delegation: {enabled: ($on == "yes"), allowedDelegates: {reader: {profile: "ask"}, tester: {profile: "apply"},
       reviewer: {profile: "audit"}, ghost: {profile: "gone"}}}}' >"$AGENT_PROFILE_CONFIG"
}

# asked WAY WORD: do it, in a shell of its own: a refusal ends it.
asked() (
  set -e
  case "$1" in
    set) _agent_mode_set "$2" ;;
    run) _agent_mode_run "$2" probe ;;
    delegate) _agent_mode_delegate "$2" probe ;;
    replay)
      mkdir -p "$(dot_agent_checkpoint_dir)"
      jq -n --arg p "$2" '{profile: $p, argv: ["probe"], env: {}}' >"$(_agent_checkpoint_file one)"
      _agent_checkpoint_replay one
      ;;
  esac
)

LAST=""
starts_row() {
  local out profile="" answer=refused
  [[ "$LAST" == "$1$2" ]] || profiles "$1" "$2"
  LAST="$1$2"
  printf 'DOT_AGENT_ROLE=%s\nDOT_AGENT_PROFILE=%s\n' "$3" "$4" >"$AGENT_STATE_FILE"
  # Its status is asked apart from the `if`, where errexit would not hold.
  # shellcheck disable=SC2086 # a way and its word
  out="$(asked $5 2>&1)"
  if [[ $? == 0 ]]; then
    answer=starts
    [[ "$out" != *"(enforcement: advisory)"* ]] || answer=warned
    profile="$(sed -n 's/^ran under //p' <<<"$out")"
    [[ "$5" != set* ]] || profile="$(sed -n 's/^DOT_AGENT_PROFILE=//p' "$AGENT_STATE_FILE")"
  elif [[ "$out" == *"ran under"* ]]; then
    answer="refused, but it ran"
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$answer" "${profile:--}"
}

saved_row() {
  local word file profile=refused kept=-
  local -a words=() asked=()
  IFS=, read -ra words <<<"$1"
  for word in "${words[@]}"; do
    [[ "$word" != n ]] || word=$'two\nlines'
    asked+=("$word")
  done
  rm -rf "$(dot_agent_checkpoint_dir)"
  if (set -e && _agent_checkpoint_save "${asked[@]}") >/dev/null 2>&1; then
    file="$(_agent_checkpoint_file "$(ls "$(dot_agent_checkpoint_dir)" | sed 's/\.json$//')")"
    profile="$(jq -r .profile "$file")"
    kept="$(jq -r '[.argv[] | if . == "two\nlines" then "n" else . end] | join(",")' "$file")"
  fi
  printf '%s\t%s\t%s\n' "$1" "$profile" "$kept"
}

kept_row() {
  rm -f "$AGENT_STATE_FILE"
  # shellcheck disable=SC2086 # the words of a row are the lines of the file
  [[ -z "$1" ]] || printf 'DOT_AGENT_%s\n' $1 >"$AGENT_STATE_FILE"
  (set -e && _agent_mode_set "$3" ${2:+"$2"}) >/dev/null 2>&1
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(sed 's/^DOT_AGENT_//' "$AGENT_STATE_FILE" | tr '\n' ' ' | sed 's/ $//')"
}

test_start "a_command_starts_under_the_profile_the_model_says"
proof_replay modes-start starts_row
test_start "a_checkpoint_keeps_the_words_the_model_keeps"
profiles no no
printf 'DOT_AGENT_PROFILE=ask\n' >"$AGENT_STATE_FILE"
proof_replay modes-save saved_row
test_start "a_new_mode_keeps_what_the_model_keeps"
proof_replay modes-keep kept_row

# Not from <(...): bash 3.2 sources nothing from there.
eval "$(sed -n '/^_agents_body()/,/^}/p' "$REPO_ROOT/plugins/agent/libexec/agents.sh")"

# written WORD: each letter of the row as a line of CLAUDE.md; letters is the
# way back.
written() {
  local i
  for ((i = 0; i < ${#1}; i++)); do
    case "${1:i:1}" in
      o) echo '<!-- one line -->' ;;
      O) echo '<!--' ;;
      c) echo '  the end -->' ;;
      b) echo ;;
      h) echo '# CLAUDE.md: rules' ;;
      r) echo '---' ;;
      p) echo '**Need richer context?** Read on.' ;;
      *) echo "a rule, ${1:i:1}" ;;
    esac
  done
}
letters() {
  sed -e 's/^a rule, //' -e 's/^<!-- one line -->$/o/' -e 's/^<!--$/O/' -e 's/^  the end -->$/c/' -e 's/^# CLAUDE.md: rules$/h/' \
    -e 's/^---$/r/' -e 's/^\*\*Need richer context?\*\* Read on\.$/p/' -e 's/^$/b/' | tr -d '\n'
}
body_row() {
  written "$1" >"$WORK/CLAUDE.md"
  printf '%s\t%s\n' "$1" "$(_agents_body "$WORK/CLAUDE.md" | letters)"
}
test_start "other_agents_get_the_lines_the_model_copies"
proof_replay context-body body_row

# What Lean proves of any CLAUDE.md, with the files that apply writes.
test_start "check_is_content_after_apply"
REPO="$WORK/repo"
mkdir -p "$REPO" && git -C "$REPO" init -q && : >"$REPO/.chezmoidata.toml"
context() {
  (cd "$REPO" && bash "$REPO_ROOT/plugins/agent/libexec/agents.sh" "$1") >/dev/null 2>&1
  echo "$?"
}
for word in o1b2 Ocb1r2 t1bt2rb3 1rbp o; do
  written "$word" >"$REPO/CLAUDE.md"
  assert_equals "0 0" "$(context render) $(context check)" "after CLAUDE.md is $word"
done
echo 'one more rule' >>"$REPO/CLAUDE.md"
assert_equals "1" "$(context check)" "and not after a change"

source "$REPO_ROOT/plugins/agent/libexec/skill.sh"
set +e
CLAUDE_SKILL="$HOME/.claude/skills/tidy" AGENTS_SKILL="$HOME/.agents/skills/tidy"
mkdir -p "$WORK/src/tidy"
printf -- '---\nname: tidy\ndescription: Tidy a folder.\n---\n' >"$WORK/src/tidy/SKILL.md"

# spot FOLDER STATE: nothing there, the same skill, or another one.
spot() {
  rm -rf "${1:?}"
  mkdir -p "${1%/*}"
  [[ "$2" == empty ]] || cp -R "$WORK/src/tidy" "$1"
  [[ "$2" != other ]] || echo "mine" >"$1/notes"
}
copies_row() {
  local target to=""
  spot "$CLAUDE_SKILL" "$1"
  spot "$AGENTS_SKILL" "$2"
  if _skill_todo "$WORK/src/tidy" "$([[ "$3" == yes ]] && echo 1 || echo 0)" >/dev/null 2>&1; then
    for target in ${SKILL_TODO[@]+"${SKILL_TODO[@]}"}; do
      case "$target" in
        "$CLAUDE_SKILL") to+=" 0" ;;
        "$AGENTS_SKILL") to+=" 1" ;;
        *) to+=" $target" ;;
      esac
    done
  else
    to=" refused"
  fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${to# }"
}
test_start "a_skill_goes_where_the_model_says"
proof_replay skill-copies copies_row

test_start "after_an_install_each_place_has_the_skill"
spot "$CLAUDE_SKILL" other
spot "$AGENTS_SKILL" empty
(set -e && skill_install "$WORK/src/tidy") >/dev/null 2>&1
assert_equals "1" "$?" "another skill is there: refused"
assert_equals "mine|no" "$(cat "$CLAUDE_SKILL/notes")|$([[ -e "$AGENTS_SKILL" ]] && echo yes || echo no)" "it stays, and nothing is copied beside it"
(set -e && skill_install "$WORK/src/tidy" --force) >/dev/null 2>&1
assert_equals "" "$(diff -r "$WORK/src/tidy" "$CLAUDE_SKILL" 2>&1 && diff -r "$WORK/src/tidy" "$AGENTS_SKILL" 2>&1)" "--force replaces it"

print_summary
