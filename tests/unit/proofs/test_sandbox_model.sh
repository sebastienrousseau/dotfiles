#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031,SC2034,SC2154,SC2317,SC2329
# proofs/Dotfiles/Sandbox.lean says when an agent is confined, what the
# sandbox leaves it and which variables it gets. Here agent-sandbox.sh decides,
# and in the sandbox of the system it runs on a program tries each path: the
# same rows for bubblewrap and for sandbox-exec (Profile.lean).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-sandbox.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
source "$REPO_ROOT/lib/dot/ai-roster.sh"
source "$REPO_ROOT/lib/dot/agent-sandbox.sh"

# A sandbox that starts, or not, as the row says.
mkdir -p "$WORK/stub"
printf '#!/usr/bin/env bash\n[[ "$WORKS" == yes ]]\n' >"$WORK/stub/agent-sandbox.sh"
start_row() {
  local how=refused _SBX_ASKED="" _SBX_NET_ASKED=on _SBX_DIR="$WORK/stub"
  [[ "$1" == - ]] || dot_sandbox_flag "$1"
  [[ "$2" == yes ]] || dot_sandbox_flag --no-network
  export WORKS="$4"
  if DOT_AGENT_SANDBOX="$3" dot_sandbox_prepare claude 2>/dev/null; then
    case " ${DOT_SANDBOX[*]-} " in
      "  ") how=plain ;;
      *" --no-network "*) how="boxed without network" ;;
      *) how=boxed ;;
    esac
  fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$how"
}
test_start "an_agent_is_confined_when_the_model_says"
proof_replay sandbox-start start_row

variable_row() {
  local plain own
  # With PATH=v no tool is found, nor needed for the answer.
  plain="$(export "$1=v" && SBX_AGENT="" && _sbx_env "$WORK" 2>/dev/null && [[ -n "${!1+set}" ]] && echo yes || echo no)"
  own="$(
    ai_roster_list() { echo OPENAI_API_KEY; }
    export "$1=v" && SBX_AGENT=codex && _sbx_env "$WORK" 2>/dev/null && [[ -n "${!1+set}" ]] && echo yes || echo no
  )"
  printf '%s\t%s\t%s\n' "$1" "$plain" "$own"
}
test_start "an_agent_gets_the_variables_the_model_gives_it"
proof_replay sandbox-variables variable_row

workspace_row() {
  local taken=no root="$WORK/root"
  mkdir -p "$root/$1" "$root/h/u"
  # The agent may write there: the plan has it. That it starts there at all
  # is another matter.
  ! (HOME="$root/h/u" SBX_WS="$root/$1" && _sbx_workspace && [[ ${#SBX_WRITE[@]} -eq 1 ]]) || taken=yes
  printf '%s\t%s\n' "$1" "$taken"
}
test_start "a_workspace_that_holds_the_home_directory_is_not_writable"
proof_replay sandbox-workspace workspace_row

test_start "the_sandbox_leaves_what_the_model_leaves"
BACKEND=none
if bwrap --unshare-user --ro-bind / / true 2>/dev/null; then
  BACKEND=bwrap
elif sandbox-exec -p '(version 1)(allow default)' true 2>/dev/null; then
  BACKEND=sandbox-exec
else
  # CI's machines have one: there it is a failure (DOT_REQUIRE_SANDBOX).
  assert_false "[[ '${DOT_REQUIRE_SANDBOX:-}' == 1 ]]" "a sandbox works on this machine"
  test_skip "no sandbox works here"
  print_summary
  exit 0
fi
TREE="$(cd "$WORK" && pwd -P)/tree"
mkdir -p "$TREE/a/b/c" "$TREE/d"
for dir in a a/b a/b/c d; do echo there >"$TREE/$dir/file"; done
# What a program inside finds: it tries, and looks at no mount.
cat >"$WORK/try" <<'EOF'
cd "$1" || exit 1
for dir in a a/b a/b/c d; do
  if { echo there >"$dir/file"; } 2>/dev/null; then
    printf 'write '
  elif cat "$dir/file" >/dev/null 2>&1; then
    printf 'read '
  else
    printf 'none '
  fi
done
EOF
# tried: what bash "$WORK/try" finds in the sandbox made from the SBX_ lists.
tried() {
  set +u # a list may be empty here, never in use, and bash 3.2 objects
  if [[ "$BACKEND" == bwrap ]]; then
    _sbx_bwrap_paths
    bwrap "${SBX_ARGS[@]}" bash "$WORK/try" "$TREE" 2>&1
  else
    SBX_NET=off SBX_AGENT=""
    sandbox-exec -p "$(_sbx_profile "$TREE-temp")" bash "$WORK/try" "$TREE" 2>&1
  fi
}
mount_row() {
  local p found
  SBX_WRITE=() SBX_PROTECT=() SBX_HIDE=() SBX_ARGS=(--unshare-user --ro-bind / / --dev /dev)
  for p in $1; do SBX_WRITE+=("$TREE/$p"); done
  for p in $2; do SBX_PROTECT+=("$TREE/$p"); done
  for p in $3; do SBX_HIDE+=("$TREE/$p"); done
  found="$(tried)"
  printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "${found% }"
}
proof_replay sandbox-mounts mount_row

print_summary
