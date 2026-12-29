#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2317,SC2329
# proofs/Dotfiles/Tools.lean says what `dot tool remove`, `install`, `update`,
# `set` and `new`, and `dot cli new`, hand on, make or refuse. Here their own
# functions decide it, with a mise that only notes what it is asked.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-tools.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" NO_COLOR=1 DOTFILES_SHOW_LOGO=0 LC_ALL=C
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME DOTFILES_NO_TUI
mkdir -p "$HOME/.local/bin" "$WORK/stand"
cat >"$WORK/stand/mise" <<'STUB'
#!/usr/bin/env bash
work="${0%/stand/*}"
if [[ "$1 ${2:-}" == "ls --prunable" ]]; then
  [[ "$(<"$work/unused")" != no-answer ]] || exit 2
  tr ';' '\n' <"$work/unused"
  exit 0
fi
{ printf mise; printf '|%s' "$@"; } >>"$work/asked"
STUB
chmod +x "${WORK:?}/stand/mise"
PATH="$WORK/stand:$PATH"

# split WORDS: the words between the | in args.
split() {
  local rest="$1|"
  args=()
  [[ "$1" != "-none-" ]] || return 0
  while [[ -n "$rest" ]]; do
    args+=("${rest%%|*}")
    rest="${rest#*|}"
  done
}
# in_tools COMMAND ARG...: a function of tool.sh, in a shell of its own.
in_tools() {
  "${BASH:-bash}" -c 'set -euo pipefail; source "$1"; shift; "$@"' _ "$REPO_ROOT/plugins/tool/libexec/tool.sh" "$@" 2>&1
}

remove_row() {
  local args out rc=0 did
  split "$1"
  printf '%s\n' "$3" >"$WORK/unused"
  : >"$WORK/asked"
  : >"$HOME/.local/bin/dot"
  [[ "$2" == - ]] || printf 'exec "/m/installs/github-sebastienrousseau-dotfiles/%s/defaults/../bin/dot" "$@"\n' "$2" >"$HOME/.local/bin/dot"
  out="$(in_tools _tool_prune ${args[@]+"${args[@]}"})" || rc=$?
  case "$rc:$(<"$WORK/asked")" in
    64:) did=usage ;;
    0:"mise|prune|--dry-run") did=preview ;;
    0:"mise|prune") did=removed ;;
    1:) if [[ "$out" == *"dot still runs from release $2,"* ]]; then did=kept; else did=unknown; fi ;;
    *) did="$rc:$(<"$WORK/asked"):$out" ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$did"
}
test_start "tool_remove_does_what_the_model_says"
proof_replay tools-remove remove_row

hand_row() {
  local args rc=0 did quiet=0
  split "$2"
  : >"$WORK/asked"
  [[ "$3" == no ]] || quiet=1
  DOTFILES_NO_TUI="$quiet" in_tools _tool_with_specs "$1" ${args[@]+"${args[@]}"} >/dev/null || rc=$?
  case "$rc" in
    0) did="$(<"$WORK/asked")" ;;
    64) did=usage ;;
    *) did="refused$(<"$WORK/asked")" ;;
  esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$did"
}
test_start "mise_gets_what_the_model_says"
proof_replay tools-hand hand_row

# Two templates, and the folder a project is made in.
for lang in python go; do
  mkdir -p "$WORK/source/templates/projects/$lang"
  echo "I am __PROJECT_NAME__" >"$WORK/source/templates/projects/$lang/README"
done
new_project() {
  cd "$WORK/here" && "${BASH:-bash}" -c 'set -euo pipefail; source "$1"
    src="$2"; require_source_dir() { printf "%s\n" "$src"; }; apply_template_security_baseline() { :; }
    cmd_new "$3" "$4"' _ "$REPO_ROOT/plugins/tool/libexec/tool.sh" "$WORK/source" "$@" 2>&1
}
project_row() {
  local out before did
  rm -rf "${WORK:?}/here"
  mkdir "$WORK/here"
  case "$3" in
    file) [[ "$2" == . || "$2" == .. || "$2" == */* || -z "$2" ]] || echo mine >"$WORK/here/$2" ;;
    folder) [[ "$2" == */* ]] || mkdir -p "$WORK/here/$2" ;;
    link-to-nothing) [[ "$2" == . || "$2" == .. || "$2" == */* || -z "$2" ]] || ln -s nowhere "$WORK/here/$2" ;;
  esac
  before="$(cd "$WORK" && find here -exec ls -ld {} + | cksum)"
  if out="$(new_project "$1" "$2")"; then
    did=made
    [[ "$(cat "$WORK/here/$2/README")" == "I am $2" ]] || did="made, and not in $2"
  else
    case "$out" in
      *"missing template or name"*) did=usage ;;
      *"Invalid template name"* | *"Invalid project name"*) did=bad-name ;;
      *"Unknown template"*) did=no-template ;;
      *"Destination exists"*) did=taken ;;
      *) did="$out" ;;
    esac
    [[ "$(cd "$WORK" && find here -exec ls -ld {} + | cksum)" == "$before" ]] || did="$did, and something changed"
  fi
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$did"
}
test_start "a_project_is_made_when_the_model_says"
proof_replay tools-project project_row

plugin_row() {
  local root="$WORK/checkout" names='"other"' shortcut="" out did=made
  rm -rf "${root:?}"
  mkdir -p "$root/schemas/cli" "$root/tools/ci" "$root/lib/dot/data" "$root/plugins" "$root/tests/unit"
  : >"$root/lib/dot/data/commands.txt"
  case "$3" in
    command) names="\"$2\"" ;;
    shortcut) shortcut="{\"name\": \"$2\"}" ;;
    old-name) printf 'alias|%s|removed|x|0\n' "$2" >"$root/lib/dot/data/commands.txt" ;;
    folder) mkdir "$root/plugins/$2" ;;
    schema) echo mine >"$root/schemas/cli/$2-status.v1.schema.json" ;;
    test) mkdir "$root/tests/unit/$2" && echo mine >"$root/tests/unit/$2/test_dot_$2.sh" ;;
    other) mkdir -p "$root/plugins/$2x" "$root/tests/unit/$2" && echo mine >"$root/tests/unit/$2/other.sh" && names="\"$2x\"" ;;
  esac
  printf '{"domains": [{"name": %s, "shortcuts": [%s]}], "builtins": []}' "$names" "$shortcut" >"$root/schemas/cli/domains.json"
  [[ "$3" == none ]] || : >"$root/tools/ci/cli_command_table.py"
  out="$("${BASH:-bash}" -c 'set -euo pipefail; source "$1"; LANG_CHOICE="$2" NAME="$3" ROOT="$4"; _check' _ \
    "$REPO_ROOT/plugins/cli/libexec/new.sh" "$1" "$2" "$root" 2>&1)" ||
    case "$?:$out" in
      64:*) did=usage ;;
      *"is not a dotfiles checkout"*) did=no-template ;;
      *"already a dot command"* | *"is there already"*) did=taken ;;
      *) did="$out" ;;
    esac
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$did"
}
test_start "a_plugin_is_made_when_the_model_says"
proof_replay tools-plugin plugin_row

print_summary
