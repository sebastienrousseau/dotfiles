#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot agent skill list: the skills in your home folder and who reads them.
# dot agent skill check [NAME...]: whether the skills in your home folder keep
# to the Agent Skills format (agentskills.io/specification), which agents read
# each, and whether two copies of one differ.
# dot agent skill install FOLDER [--force] [--dry-run]: copy one skill to
# where every agent finds it.
#
# The four agents read the same SKILL.md, so there is nothing to translate;
# they differ in where they look (their documentation, 2026-12-28). Claude
# Code reads ~/.claude/skills, Codex and Copilot ~/.agents/skills, OpenCode
# both. A copy and not a link: Copilot does not say that it follows links.
#
# Sourced by aibom.sh too. Bash 3.2 compatible.

set -euo pipefail

SKILL_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SKILL_DIR" == /* ]] || SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SKILL_DIR/../../../lib/dot}/sdk.sh"

# skill_places: "folder<TAB>the agents that read it" for each user-level
# skills folder; the first two are where install copies to.
skill_places() {
  printf '%s\t%s\n' \
    "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/skills" "claude opencode" \
    "$HOME/.agents/skills" "codex copilot opencode" \
    "$HOME/.copilot/skills" "copilot" \
    "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/skills" "opencode"
}

# skill_field FILE KEY: the value of a top-level KEY of FILE's frontmatter on
# one line, a block or continued value joined with spaces.
skill_field() {
  awk -v key="$2" '
    NR == 1 { if ($0 !~ /^---[ \t\r]*$/) exit; next }
    /^---[ \t\r]*$/ { exit }
    { sub(/\r$/, "") }
    /^[^ \t#]/ { on = (index($0, key ":") == 1); if (!on) next; $0 = substr($0, length(key) + 2) }
    on { gsub(/^[ \t]+|[ \t]+$/, ""); if ($0 != "" && $0 !~ /^[|>][-+0-9]*$/) { out = out s $0; s = " " } }
    END {
      if (out ~ /^".*"$/ || out ~ /^\047.*\047$/) out = substr(out, 2, length(out) - 2)
      print out
    }' "$1"
}

skill_sha() { { shasum -a 256 "$@" 2>/dev/null || sha256sum "$@"; } | awk '{ print $1 }'; }

# skill_digest FOLDER: the SHA-256 of the list of its files, each with its own
# SHA-256: the same for the same files, wherever they are.
skill_digest() {
  local file list=""
  while IFS= read -r file; do
    list+="$(cd "$1" && skill_sha "$file")  $file"$'\n'
  done < <(cd "$1" && find -L . -type f ! -name .DS_Store | LC_ALL=C sort)
  printf '%s' "$list" | { shasum -a 256 2>/dev/null || sha256sum; } | awk '{ print $1 }'
}

# skill_problems FOLDER [NAME]: what the format forbids, one problem a line.
# NAME is what the folder is called, when it is not its last word.
skill_problems() {
  local file="$1/SKILL.md" want="${2:-${1##*/}}" name about
  [[ -f "$file" ]] || {
    echo "has no SKILL.md"
    return
  }
  name="$(skill_field "$file" name)"
  about="$(skill_field "$file" description)"
  if [[ ! "$name" =~ ^[a-z0-9]+(-[a-z0-9]+)*$ || ${#name} -gt 64 ]]; then
    echo "name '$name' is not 1 to 64 lower-case letters, digits and single hyphens"
  elif [[ "$name" != "$want" ]]; then
    echo "name '$name' is not its folder's, '$want'"
  fi
  [[ -n "$about" && ${#about} -le 1024 ]] || echo "the description has ${#about} characters, not 1 to 1024"
}

# skill_list: "name<TAB>folder<TAB>agents<TAB>digest" of each installed skill.
skill_list() {
  local place agents dir
  while IFS=$'\t' read -r place agents; do
    for dir in "$place"/*/; do
      dir="${dir%/}"
      [[ ! -f "$dir/SKILL.md" ]] || printf '%s\t%s\t%s\t%s\n' "${dir##*/}" "$dir" "$agents" "$(skill_digest "$dir")"
    done
  done < <(skill_places)
}

# _skill_at PATH: PATH as people write it, from ~.
_skill_at() {
  if [[ "$1" == "$HOME"/* ]]; then printf '~%s' "${1#"$HOME"}"; else printf '%s' "$1"; fi
}

# _skill_readers: the agents on stdin once each, as "claude, opencode".
_skill_readers() { tr ' ' '\n' | sed '/^$/d' | sort -u | paste -sd, - | sed 's/,/, /g'; }

# _skill_look LIST NAME: set SKILL_AGENTS to who reads the skill, and
# SKILL_FAULTS to what is wrong with it, one fault a line.
_skill_look() {
  local name dir agents digest first="" readers="" text
  SKILL_FAULTS=""
  while IFS=$'\t' read -r name dir agents digest; do
    [[ "$name" == "$2" ]] || continue
    readers+=" $agents"
    text="$(skill_problems "$dir")"
    [[ -z "$text" ]] || SKILL_FAULTS+="$text ($(_skill_at "$dir"))"$'\n'
    [[ -z "$first" || "$first" == "$digest" ]] || SKILL_FAULTS+="differs from the other copy ($(_skill_at "$dir"))"$'\n'
    first="${first:-$digest}"
  done <<<"$1"
  SKILL_AGENTS="$(_skill_readers <<<"$readers")"
  [[ -n "$first" ]] || SKILL_FAULTS="not installed"
}

# _skill_print HOW NAME: one skill as looked at: a line for people (list), a
# line and its faults (check), or an object (json).
_skill_print() {
  local text
  case "$1" in
    json)
      jq -nc --arg name "$2" --arg agents "$SKILL_AGENTS" --arg faults "$SKILL_FAULTS" \
        '{name: $name, agents: ($agents | split(", ")), problems: ($faults | split("\n") | map(select(. != "")))}'
      ;;
    list) ui_info "$2" "$SKILL_AGENTS" ;;
    *)
      [[ -n "$SKILL_FAULTS" ]] || ui_ok "$2" "read by $SKILL_AGENTS"
      while IFS= read -r text; do [[ -z "$text" ]] || ui_err "$2" "$text"; done <<<"$SKILL_FAULTS"
      ;;
  esac
}

# skill_report HOW [NAME...]: those skills, or all; 1 when one has a fault.
skill_report() {
  local how="$1" list name rc=0
  shift
  list="$(skill_list)"
  [[ $# -gt 0 ]] || while IFS= read -r name; do set -- "$@" "$name"; done < <(cut -f1 <<<"$list" | sed '/^$/d' | sort -u)
  [[ $# -gt 0 || "$how" == json ]] || ui_info "Skills" "none installed"
  for name in "$@"; do
    _skill_look "$list" "$name"
    _skill_print "$how" "$name"
    [[ -z "$SKILL_FAULTS" ]] || rc=1
  done
  return "$rc"
}

# skill_json [NAME...]: the report as agent/skills.v1.
skill_json() {
  local rows rc=0
  has_command jq || die "--json needs jq"
  rows="$(skill_report json "$@")" || rc=1
  jq -sc '{schema: "agent/skills.v1", skills: .}' <<<"$rows"
  return "$rc"
}

# dot agent skill list [--json] shows them and does not judge.
skill_show() {
  if [[ "${1:-}" == --json ]]; then skill_json || true; else skill_report list || true; fi
}

# dot agent skill check [NAME...] [--json]
skill_check() {
  local json=0 word
  local -a names=()
  for word in "$@"; do
    if [[ "$word" == --json ]]; then json=1; else names+=("$word"); fi
  done
  if [[ "$json" == 1 ]]; then
    skill_json ${names[@]+"${names[@]}"}
  else
    skill_report check ${names[@]+"${names[@]}"}
  fi
}

# _skill_copy FOLDER TARGET: make TARGET a copy of FOLDER, replaced at once.
_skill_copy() {
  local new="${2%/*}/.${2##*/}.$$"
  mkdir -p "${2%/*}"
  cp -RP "$1" "$new" || {
    rm -rf "${new:?}"
    return 1
  }
  # A link here is taken away as a link; what it names stays.
  if [[ -L "$2" ]]; then rm -f "${2:?}"; else rm -rf "${2:?}"; fi
  mv "$new" "$2"
}

# _skill_source FOLDER: its real path, once it is a skill that can be copied.
_skill_source() {
  local dir problems problem
  dir="$(cd -P "$1" 2>/dev/null && pwd -P)" || {
    ui_err "$1" "no such folder" >&2
    return 1
  }
  problems="$(skill_problems "$dir")"
  [[ -z "$(find "$dir" -type l | head -n 1)" ]] || problems+="${problems:+$'\n'}it holds symbolic links, which a copy would break"
  [[ -z "$problems" ]] || {
    while IFS= read -r problem; do ui_err "${dir##*/}" "$problem" >&2; done <<<"$problems"
    return 1
  }
  printf '%s\n' "$dir"
}

# _skill_todo SOURCE FORCE: set SKILL_TODO to the copies to make; 1, having
# said so, when another skill of that name is in the way.
_skill_todo() {
  local place target digest rc=0
  SKILL_TODO=()
  digest="$(skill_digest "$1")"
  while IFS=$'\t' read -r place _; do
    target="$place/${1##*/}"
    if [[ ! -e "$target" && ! -L "$target" ]]; then
      SKILL_TODO+=("$target")
    elif [[ -d "$target" && "$(skill_digest "$target")" == "$digest" ]]; then
      ui_ok "$(_skill_at "$target")" "the same already"
    elif [[ "$2" == 1 ]]; then
      SKILL_TODO+=("$target")
    else
      ui_err "$(_skill_at "$target")" "a different skill is there (--force replaces it)" >&2
      rc=1
    fi
  done < <(skill_places | head -n 2)
  return "$rc"
}

# _skill_args WORD...: set SKILL_FROM, SKILL_FORCE and SKILL_DRY.
_skill_args() {
  local usage="dot agent skill install <folder> [--force] [--dry-run]"
  SKILL_FROM="" SKILL_FORCE=0 SKILL_DRY=0
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --force) SKILL_FORCE=1 ;;
      --dry-run | -n) SKILL_DRY=1 ;;
      *)
        [[ -z "$SKILL_FROM" ]] || dot_usage_error "one folder at a time" "$usage"
        SKILL_FROM="$1"
        ;;
    esac
    shift
  done
  [[ -n "$SKILL_FROM" ]] || dot_usage_error "missing folder" "$usage"
}

skill_install() {
  local from target
  _skill_args "$@"
  from="$(_skill_source "$SKILL_FROM")" || return 1
  _skill_todo "$from" "$SKILL_FORCE" || return 1
  for target in ${SKILL_TODO[@]+"${SKILL_TODO[@]}"}; do
    if [[ "$SKILL_DRY" == 1 ]]; then
      ui_info "$(_skill_at "$target")" "would be copied"
    else
      _skill_copy "$from" "$target" || return 1
      ui_ok "$(_skill_at "$target")" "copied"
    fi
  done
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  case "${1:-list}" in
    list) skill_show "${@:2}" ;;
    check) skill_check "${@:2}" ;;
    install) skill_install "${@:2}" ;;
    *) dot_usage_error "unknown subcommand" "dot agent skill list|check|install" ;;
  esac
fi
