#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2154
# proofs/Dotfiles/Profile.lean is the profile dot gives to sandbox-exec, and
# what follows from it. Here agent-sandbox.sh writes the profile: it has the
# model's rules, in the same order, and answers as the model does. That macOS
# does as the profile says is tried in test_sandbox_model.sh on a Mac.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-profile.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" XDG_DATA_HOME="$WORK/home/.local/share"
export XDG_STATE_HOME="$WORK/home/.local/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1
unset CLAUDE_CONFIG_DIR CODEX_HOME DOT_SANDBOX_HIDE
mkdir -p "$HOME"
source "$REPO_ROOT/lib/dot/ai-roster.sh"
source "$REPO_ROOT/lib/dot/agent-sandbox.sh"

ask() { python3 "$REPO_ROOT/tests/framework/sbpl_eval.py" "$WORK/profile" "$@"; }

# write_profile NETWORK KEYCHAIN WRITE PROTECT HIDE: the lists with a colon
# between two paths.
write_profile() {
  local IFS=:
  SBX_NET=off SBX_AGENT=""
  [[ "$1" == no ]] || SBX_NET=on
  [[ "$2" == no ]] || SBX_AGENT="${AI_ROSTER_KEYCHAIN[0]}"
  # shellcheck disable=SC2206 # split at the colons
  SBX_WRITE=($3) SBX_PROTECT=($4) SBX_HIDE=($5)
  unset IFS
  _sbx_profile /t/tmp >"$WORK/profile"
}

: >"$WORK/rules" && : >"$WORK/answers"
while IFS= read -r setup; do
  proof_columns "$setup"
  write_profile "${cols[@]}"
  ask --rules | while IFS= read -r rule; do printf '%s\t%s\n' "$setup" "$rule"; done >>"$WORK/rules"
  while IFS= read -r line; do
    [[ "$line" != "$setup"$'\t'* ]] || printf '%s\n' "${line%$'\t'*}"
  done <"$PROOF_VECTORS/profile-answers.tsv" >"$WORK/asked"
  cut -f 6,7 "$WORK/asked" | ask - | paste "$WORK/asked" - >>"$WORK/answers"
done < <(cut -f 1-5 "$PROOF_VECTORS/profile-rules.tsv" | uniq)

test_start "the_profile_has_the_rules_of_the_model"
proof_differences profile-rules "$WORK/rules"
test_start "the_profile_answers_as_the_model_does"
proof_differences profile-answers "$WORK/answers"

# A rule is about the path the kernel sees. Settings that are not there yet,
# in a folder that is a link, would otherwise be named by the wrong one.
test_start "a_missing_path_is_named_by_its_real_folder"
mkdir -p "$WORK/real/claude" "$WORK/ws"
ln -s "$WORK/real" "$WORK/linked"
ln -s "$WORK/linked/claude" "$HOME/.claude"
assert_equals "$WORK/real/claude/a/b" "$(_sbx_real "$HOME/.claude/a/b")" "through two links, two folders deep"
assert_equals "/missing" "$(_sbx_real /missing)" "at the top"
SBX_AGENT=claude SBX_WS="$WORK/ws" SBX_NET=on SBX_WRITE=() SBX_PROTECT=() SBX_HIDE=()
_sbx_plan
_sbx_profile "$WORK/tmp" >"$WORK/profile"
assert_equals "yes no no" "$(for name in made settings.local.json hooks/x; do
  printf 'file-write-create\t%s\n' "$WORK/real/claude/$name"
done | ask - | paste -sd ' ' -)" "an agent whose folder is a link cannot make settings that start programs"

print_summary
